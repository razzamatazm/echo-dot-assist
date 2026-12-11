# Crumpet Port: Echo Dot 3rd Gen Refresh to Home Assistant Satellite

Status doc for porting echo-dot-assist to the Echo Dot 3rd Gen Refresh (C78MP8, codename `crumpet`).
Three units on hand; first unit rooted and running hassmic on stock Fire OS as of 2026-12-05.

## Device identity

| Field | Value |
|---|---|
| Model | Echo Dot (3rd Gen, refresh) |
| Model number | C78MP8 |
| Codename | crumpet |
| SoC | MediaTek MT8167, ARMv7 Cortex-A53 x2, 32-bit |
| ABI | armeabi-v7a |
| Android / API | 7.1.2 / 25 |
| Fire OS | NS65751 (build 0013759592580) |
| Kernel | 4.4.22+ |
| Active slot | B (cmdline `androidboot.slot_suffix=_b`) |
| ro.product.device | crumpet |
| TWRP | 3.7.0_9-0 (RAM-booted, volatile) |

## Hardware

Identical audio/LED/sensor silicon to donut (Echo Dot 3 2018, D9N29T, MT8516). Different SoC.

### i2c bus map (from /sys/bus/i2c/devices/ in TWRP)

| Bus-Addr | Part | Role | Notes |
|---|---|---|---|
| 0-0018 | TI TLV320AIC3101 | Mic ADC #1 | Same as donut |
| 0-001a | TI TLV320AIC3101 | Mic ADC #2 | Same as donut |
| 0-0039 | AMS TSL2572 | Ambient light sensor | Same as donut |
| 0-003f | ISSI IS31FL3236 | LED ring driver | Same as donut, 12 RGB LEDs |
| 0-0044 | TI TAS2770 | Speaker amplifier | Same as donut (pvt boards) |
| 0-0063 | Unknown | (investigate) | |
| 1-0057 | CPU core regulator | **DO NOT TOUCH** | mp-prq report warns this explicitly |
| 2-0044 | TI TAS2770 | Speaker amp (DTB path) | Kernel DT routes here; 0-0044 is the actual |

### Storage layout

NAND, not eMMC. UBI volumes on MTD, not block partitions. This is the key difference from donut.

**MTD partitions** (`/proc/mtd`):

| MTD | Size | Name | Notes |
|---|---|---|---|
| mtd0 | 256 KB | brhgptpl_0 | Preloader slot 0 |
| mtd1 | 768 KB | reserve0 | |
| mtd2 | 1.5 MB | lk_a | Little Kernel bootloader A |
| mtd3 | 1.5 MB | lk_b | Little Kernel bootloader B |
| mtd4 | 256 KB | brhgptpl_1 | Preloader slot 1 |
| mtd5 | 1.75 MB | reserve1 | |
| mtd6 | 2 MB | idme_nand | Amazon device identity/config |
| mtd7 | 256 KB | brhgptpl_2 | Preloader slot 2 |
| mtd8 | 1.75 MB | reserve2 | |
| mtd9 | 2 MB | misc | A/B boot control |
| mtd10 | 256 KB | brhgptpl_3 | Preloader slot 3 |
| mtd11 | 1.75 MB | reserve3 | |
| mtd12 | 5 MB | tee1 | Trusted Execution Environment |
| mtd13 | 15.25 MB | boot_a | Boot image slot A |
| mtd14 | 5 MB | tee2 | TEE slot 2 |
| mtd15 | 15.25 MB | boot_b | Boot image slot B |
| mtd16 | 8 MB | persist | Persistent data (UBI device ubi0) |
| mtd17 | 448 MB | userdata | Main UBI device (ubi1) |

**UBI volumes** (on mtd17 / ubi1):

| Volume | Name | Size | Filesystem |
|---|---|---|---|
| ubi1_0 | system_a | ~130 MB | squashfs (read-only, mounted as ubiblock) |
| ubi1_1 | system_b | ~130 MB | squashfs (read-only, mounted as ubiblock) |
| ubi1_2 | cache | (dynamic) | ubifs |
| ubi1_3 | userdata | (dynamic) | ubifs |

**ubi0** is on mtd16 (persist), volume ubi0_0 = `persist`.

This is the single hardest difference from donut: donut's system is ext4, writable after remount. Crumpet's
system is squashfs on UBI, immutable. See [Install method](#install-method) below.

## Bootchain

The Crumpet bootchain lives in `/Users/tylerhereford/repos/twrp-device-amazon-echo-mt8167`. No BROM exploit needed
(unlike donut's kamakiri). Entry:

1. Unplug power
2. Connect USB data cable to PC
3. Hold **Action button** (dot button)
4. Plug power in while holding
5. Release when PC detects Fastboot USB (`0BB4:0C01`)

This gets you to LK fastboot. From there, `tools/run_crumpet_fastboot.py` RAM-boots TWRP. The TWRP session
is volatile: a power cycle returns to stock Fire OS.

### Persistent bootchain (brick risk)

`Install-Crumpet.ps1` / `install-crumpet.sh` can flash a persistent bootchain patch to `brhgptpl_0` (preloader)
and `tee1`. This survives reboots but **has permanent brick risk** if power is lost mid-write or the hardware
variant is unsupported. BROM access would be needed to recover, and there is none for crumpet.

### Root ADB on stock Fire OS

The `-RootAdb` mode patches the active slot's `boot` image (4-byte adbd auto-root branch + 2 sepolicy rules)
and flashes it. Zero bytes written to system or userdata. SELinux stays enforcing. This gives root adb
over USB and Wi-Fi (tcp/5555) on stock Fire OS after reboot.

## Comparison to donut

| Aspect | donut (D9N29T) | crumpet (C78MP8) |
|---|---|---|
| SoC | MT8516 (arm64 capable) | MT8167 (armv7 only) |
| Unlock method | kamakiri (BROM exploit via USB test pads) | Crumpet bootchain (LK fastboot, action button) |
| System filesystem | ext4 on eMMC, remountable rw | squashfs on UBI, read-only |
| A/B scheme | eMMC partitions | UBI volumes (ubiblock) |
| Alexa stack | puffin | puffin (identical) |
| libmixerAPI.so ABI | (baseline) | **byte-identical stubs** |
| libpryon.so ABI | (baseline) | **byte-identical stubs** |
| Amp | TAS2770 @ i2c 2-0044 | TAS2770 @ i2c 2-0044 (same) |
| Mics | 2x TLV320AIC3101 @ 0-0018, 0-001a | Same |
| LED ring | IS31FL3236 @ 0-003f | Same |
| Light sensor | TSL2572 @ 0-0039 | Same |
| Bluetooth | MTK combo /dev/stpbt | Same (verify) |
| board.c | (baseline) | Identical for now, pending input device verification |

## ABI validation (phase 0) -- DONE

Compared `devices/donut/stubs/*.syms` against `devices/crumpet/stubs/*.syms`:

- `libmixerAPI.syms`: **identical**
- `libpryon.syms`: **identical**
- `libopus.syms`: **identical**
- `libz.syms`: **identical**

All four stub files are byte-for-byte matches. hassmic links unchanged against crumpet's stock libraries.
This was the go/no-go check and it passed.

## Install method

This is the novel work. donut uses `INSTALL=twrp-ab` which remounts ext4 rw and writes files in place.
Crumpet cannot do that: squashfs is immutable.

### Approach: squashfs repack + UBI volume write

1. Read the inactive slot's squashfs image (e.g. system_a if booted on _b)
2. Unsquash it
3. Overlay hassmic files: `/system/hassmic/` tree, patched sepolicy, hassmic.rc
4. Repack as squashfs (mksquashfs, same compression settings as stock)
5. Write the new squashfs back to the UBI volume via `ubiupdatevol` (TWRP has this)
6. Switch the active slot to the modified one
7. Reboot. If it fails, switch back to the unmodified slot (instant rollback)

The A/B slot scheme gives natural rollback: the unmodified slot is always there.

TWRP already does UBI volume writes for image restores, so the write primitive exists. The
`install-crumpet.sh` installer already knows how to work with these partitions.

### Sepolicy

donut uses `firmware/donut/magiskpolicy32` (Magisk's ARM32 binary). Crumpet can use the same binary
(both are armv7). The rules in `devices/crumpet/sepolicy.rules` are the same as donut's. The difference
is where the patched policy goes: on donut it's written to the live `/sepolicy`; on crumpet it needs to
be baked into the squashfs image.

Alternatively, the crumpet bootchain's `-RootAdb` mode already patches sepolicy in the boot image
(two rules: `allow init su:process transition` + `genfscon ramfs /`). hassmic's rules could be added
to that same boot-image patch, keeping system untouched.

## Port status

### Done

- [x] Phase 0: ABI validation (all four stub files identical to donut)
- [x] Scaffolded `devices/crumpet/` from donut
- [x] `device.conf` adapted: C78MP8, crumpet, NS65751, correct hardware addresses, puffin identity
- [x] board.c, device.mk, hassmic.rc, kconfig, sepolicy.rules carried from donut
- [x] Stubs directory populated (identical to donut)
- [x] Bootchain unlocked on first unit (pvt board variant)
- [x] Full NAND backup taken
- [x] TWRP RAM-boot verified working (action button + fastboot)
- [x] Stock Fire OS boots under new bootchain with root ADB
- [x] i2c device map confirmed from live device
- [x] UBI volume layout documented
- [x] System libs verified present (`/sb/system/lib/libmixerAPI.so`, `libpryon.so`, `libasp.so`, `mixer`)
- [x] Input devices confirmed identical to donut (event0=ACCDET, event1=gpio-privacy, event2=hwmdata, event3=gpio-keys)
- [x] Firmware libs pulled from device to `firmware/crumpet/rootfs/system/lib/` (libmixerAPI.so, libpryon.so, libasp.so, libopus.so, libz.so, plus mixer and ledctrl binaries)
- [x] Stock build.prop and sepolicy pulled for reference
- [x] Cross-compile hassmic for crumpet: `make DEVICE=crumpet` succeeds (NDK r21e macOS via Rosetta 2, GNU coreutils in PATH)
- [x] All device binaries built: hassmic, mixcap, mixplay, pryon_test, aed_test, whisper_test, otatool, plugrun, runas, latency
- [x] hassmic deployed to `/data/local/hassmic/` via `scripts/deploy.sh`
- [x] Root ADB patched onto boot_b via `patch_fireos_root_adb.py --skip-bootchain` (40 blocks written to mtd15, verified readback, USB + Wi-Fi tcp/5555, host key authorized)
- [x] **Root cause of boot_b failure found and fixed.** The boot_b root ADB patch was fine, but the bootchain patch was never installed. Without it, stock TEE's boot image hash verification rejects the modified boot image. All 20 TEE1 blocks matched stock reference hashes, confirming no bootchain patch was present.
- [x] **IDME offset bug fixed.** `device_data.py` and `build_bootchain.py` hardcoded the IDME v2.1 container at offset `0x180000` (block 6), but on this unit it lives at `0x100000` (block 4). Added `find_idme_container()` to `firmware_formats.py` that scans erase-block boundaries for `beefdeed2.1\0` magic. Fixed in both repo root (`tools/`) and bundle (`crumpet-twrp-fastboot/tools/`) copies.
- [x] **keystone-engine dependency fixed for Python 3.13.** Python 3.13 removed `distutils`; fixed by installing `setuptools` (provides shim) and symlinking `/opt/homebrew/lib/libkeystone.dylib` into the keystone package directory.
- [x] **Bootchain patch installed.** `install-crumpet.sh --root-adb` wrote 7 regions: tee1 blocks 0-4,11 and brhgptpl_0 block 0. All verified on readback. This disables runtime boot/TEE2 whole-image hash checks, allowing modified boot images to pass.
- [x] **Root ADB on stock Fire OS verified working.** Fire OS boots on slot B with `uid=0(root)`, SELinux `Enforcing`, build NS65751. ADB available over USB (serial `G8M1B005110506XR`) and Wi-Fi tcp/5555.
- [x] **hassmic runs on live Fire OS.** `run.sh` launches successfully: mic capture at 16kHz mono, Alexa wake word active, Bluetooth ready (94:3A:91:EC:98:61), arbitration port 28930. Looking for Home Assistant controller on the network. One cosmetic issue: `failed to open idme_nand for reading: Permission denied` (SELinux blocks hassmic from reading IDME directly, non-functional).

### TODO

- [x] **Phase 2c: Connect hassmic to Home Assistant.** ESPHome port 26053 and settings page port
      28931 are open and reachable from the network. The issue blocking startup was that `run.sh`
      started `avahi-daemon &` as a child of the shell; after `exec`, it became hassmic's child, and
      Amazon's DHA module blocked in `do_wait` during startup waiting for all children. Fixed by
      wrapping avahi-daemon in `(setsid ... &)` so it runs in its own session. Self test passes.
      **Remaining**: add the device in Home Assistant's ESPHome integration at 10.10.0.172:26053
      and test a full voice pipeline round-trip (wake word -> STT -> intent -> TTS -> speaker).
- [ ] **Phase 2d: Verify speaker output.** hassmic's audio capture works. Confirm TTS audio plays
      through the speaker (TAS2770 amp). Test announcement playback from HA.
- [ ] **Phase 3: Verify input devices.** From running Fire OS, confirm:
      - Keypad event node (`/dev/input/event?` for action button, volume up/down)
      - Mute latch (`gpio-privacy` sysfs path and input event)
      - LED ring frame path (`/sys/bus/i2c/devices/0-003f/frame`)
      - Bluetooth device path (`/dev/stpbt`)
      - Thermal zone name (`mtktscpu`)
      Update `board.c` and `device.conf` if anything differs.
- [ ] **Phase 4: Write setup.sh for crumpet.** Replace donut's kamakiri/XDA-based setup with
      crumpet bootchain steps. Reference the installer in
      `/Users/tylerhereford/repos/twrp-device-amazon-echo-mt8167`.
- [x] **Phase 5: Install path (2026-12-10).** Not a squashfs repack: the factory copy lives in
      `/data/hassmic-factory` (device.conf `FACTORY_DIR`), and the ramdisk's starters (`boot-fw.sh`,
      `boot-sat.sh`) hand over to its `boot.sh` with `HASSMIC_SYS` set. `scripts/install-data.sh` (through
      `install-system.sh`) installs it; `sysinstall.sh` writes a factory copy on /data without remount or label;
      main.sh restarts `SAT_SERVICE` (`hassmic_sat`). Tried on the .172 unit: install, a push from
      `ota-push.sh`, reboot, self test, promotion into `/data/hassmic-factory`, Home Assistant connected.
      Open: the light ring's own animations (`/system/etc/led-resources` is squashfs).
- [ ] **Phase 6: Write crumpet README.md.** Replace the donut copy with crumpet-specific install
      instructions. Reference the bootchain repo, not XDA/kamakiri.
- [ ] **Phase 7: Second and third units.** Run the full flow end-to-end on a fresh device to
      validate the instructions. Document any board variant differences (pvt vs mp-prq).
- [ ] **Wi-Fi motion kernel module.** donut's is MT8516/arm64. Crumpet is MT8167/armv7. This is
      an optional feature; stub it out for v1, build later if needed.
- [ ] **OTA firmware .bin SHA256.** Source the NS65751 OTA and pin its hash in device.conf. Only
      needed for builds against the OTA (this unit is rooted, so its own /system is the source).
- [ ] **probe.md5.** Generate from the live device's stock binaries (`scripts/probe.sh` or by hand).

## Instructions for additional units

You have three crumpet Dots. Each one follows the same path. The bootchain repo handles the unlock,
this doc handles the hassmic port.

### Per-unit checklist

1. **Enter fastboot.** Unplug power. Connect USB. Hold action button. Plug power. Wait for
   `0BB4:0C01` on USB.

2. **RAM-boot TWRP.**
   ```bash
   cd /Users/tylerhereford/repos/twrp-device-amazon-echo-mt8167
   python3 tools/run_crumpet_fastboot.py
   ```
   Wait for TWRP. Confirm: `adb devices` shows `0123456789ABCDEF recovery`.

3. **Full NAND backup.** From TWRP or using the bootchain tools:
   ```bash
   python3 tools/backup_device.py --output backups/unit-N/
   ```
   Or via TWRP UI: Backup > select all partitions > swipe. Pull the backup:
   ```bash
   adb pull /sdcard/TWRP/BACKUPS/ backups/unit-N/
   ```
   **Do not skip this.** The persistent bootchain patch and any system writes are irreversible
   without a backup and BROM access.

4. **Install persistent bootchain** (optional, enables reboot-to-TWRP without PC):
   ```bash
   ./install-crumpet.sh --bootchain-only
   ```
   Or for root ADB on stock Fire OS:
   ```bash
   ./install-crumpet.sh --root-adb
   ```
   **Brick risk.** Keep power connected throughout. Do not interrupt.

5. **Reboot to Fire OS.** `adb reboot` from TWRP, or power cycle if no persistent bootchain.

6. **Verify root ADB.** Once Fire OS boots:
   ```bash
   adb connect <ip>:5555   # if Wi-Fi ADB was enabled
   adb shell id             # should show uid=0(root)
   ```

7. **Pull firmware libs** (once per firmware version, shared across units):
   ```bash
   mkdir -p firmware/crumpet/rootfs/system/lib
   adb pull /system/lib/libmixerAPI.so firmware/crumpet/rootfs/system/lib/
   adb pull /system/lib/libpryon.so    firmware/crumpet/rootfs/system/lib/
   adb pull /system/lib/libasp.so      firmware/crumpet/rootfs/system/lib/
   adb pull /system/lib/libopus.so     firmware/crumpet/rootfs/system/lib/
   adb pull /system/lib/libz.so        firmware/crumpet/rootfs/system/lib/
   adb pull /system/bin/mixer          firmware/crumpet/rootfs/system/bin/
   ```

8. **Build hassmic.**
   ```bash
   make DEVICE=crumpet          # with firmware libs
   # or
   make DEVICE=crumpet STUBS=1  # without firmware, links against stubs
   ```

9. **Deploy and test** (no system writes):
   ```bash
   DEVICE=crumpet scripts/deploy.sh    # pushes to /data/local/hassmic/
   adb shell sh /data/local/hassmic/run.sh
   ```
   Test: speak "Alexa" near the Dot. The LED ring should light up and hassmic should
   open a voice pipeline to Home Assistant.

10. **Install to system** (once tested, writes the inactive slot):
    ```bash
    DEVICE=crumpet scripts/install-system.sh   # the factory copy into /data/hassmic-factory (scripts/install-data.sh)
    ```

### Board variant notes

The mp-prq report (pasted context from the previous session) describes a different board variant:

| Aspect | pvt (this unit) | mp-prq (report) |
|---|---|---|
| Amp address | i2c 2-0044 (matches donut DTB) | i2c 0-0034 (not in DTB, needs userspace shim) |
| Amp part | TAS2770 | TAS2770-family, register-compatible |
| TDM settings | Stock DTB works | Must leave frame/polarity at amp default or TDM clock errors |
| Sound out of box | Yes (stock driver works) | No (driver writes to empty 0x44, shim needed at 0x34) |

If any of your three units is mp-prq, the amp will need the userspace shim described in the report.
Check by probing i2c after boot:
```bash
# From root ADB on Fire OS:
cat /sys/bus/i2c/devices/2-0044/name    # pvt: tas2770 or similar
# If nothing at 2-0044, check:
i2cdetect -y 0                          # mp-prq: amp at 0x34
```

## Key files

| File | Purpose |
|---|---|
| `devices/crumpet/device.conf` | Device identity, install method, service names, hardware paths |
| `devices/crumpet/board.c` | Hardware constants (buttons, LED, speaker, thermal) |
| `devices/crumpet/device.mk` | Build config (target arch, kernel module) |
| `devices/crumpet/hassmic.rc` | Android init service definition for hassmic |
| `devices/crumpet/kconfig` | Kernel module build config |
| `devices/crumpet/sepolicy.rules` | SELinux policy rules for hassmic's domain |
| `devices/crumpet/setup.sh` | Guided installer steps (TODO: rewrite for crumpet bootchain) |
| `devices/crumpet/stubs/` | Symbol stubs for linking without firmware (identical to donut) |
| `devices/crumpet/probe.md5` | Expected MD5s of stock binaries (TODO: generate from device) |
| `devices/crumpet/README.md` | User-facing install guide (TODO: rewrite from donut copy) |

## Build notes (macOS Apple Silicon)

The upstream Makefile assumes Linux. Building on macOS requires:

1. **Rosetta 2** (NDK r21e ships x86_64 binaries only):
   ```bash
   softwareupdate --install-rosetta --agree-to-license
   ```

2. **GNU coreutils and grep** (macOS `wc -c` outputs leading whitespace that breaks Makefile checks):
   ```bash
   brew install coreutils grep
   ```

3. **macOS NDK r21e** (not the Linux one):
   ```bash
   curl -fSL -o toolchain/ndk-mac.zip https://dl.google.com/android/repository/android-ndk-r21e-darwin-x86_64.zip
   unzip -q -o toolchain/ndk-mac.zip -d toolchain/
   rm toolchain/ndk-mac.zip
   ```

4. **Build command** (overrides the hardcoded linux-x86_64 paths):
   ```bash
   NDK_PREBUILT=toolchain/android-ndk-r21e/toolchains/llvm/prebuilt/darwin-x86_64
   PATH="/opt/homebrew/opt/coreutils/libexec/gnubin:/opt/homebrew/opt/grep/libexec/gnubin:$PATH" \
     make DEVICE=crumpet \
       CC="$NDK_PREBUILT/bin/armv7a-linux-androideabi24-clang" \
       AR_ARM="$NDK_PREBUILT/bin/llvm-ar"
   ```

5. **Deploy**:
   ```bash
   DEVICE=crumpet CC="$NDK_PREBUILT/bin/armv7a-linux-androideabi24-clang" \
     AR_ARM="$NDK_PREBUILT/bin/llvm-ar" \
     PATH="/opt/homebrew/opt/coreutils/libexec/gnubin:/opt/homebrew/opt/grep/libexec/gnubin:$PATH" \
     scripts/deploy.sh
   ```

The kernel module (Wi-Fi motion) won't build on macOS (needs Linux kernel headers and a cross-compiler
for the device's kernel architecture). It's optional and stubbed out for v1.

## Open questions

1. **Is `INSTALL=twrp-ab` salvageable for crumpet, or does it need a new install mode?**
   The existing code assumes ext4 remount. Crumpet needs squashfs repack. Probably a new code path
   behind a flag in device.conf rather than a whole new install mode, since the A/B slot switching
   logic is shared.

2. **Boot-image-only approach?** The crumpet bootchain's `-RootAdb` already patches boot without
   touching system. Could hassmic's init and sepolicy live entirely in the boot image (like
   `INSTALL=boot` for checkers), avoiding system writes altogether? This would be simpler and safer
   but means hassmic binaries go in `/data` with no `/system/hassmic` factory copy.

3. **Kernel module (Wi-Fi motion).** MT8167 kernel sources? The stock kernel is 4.4.22. donut's
   module is built against MT8516 headers. Stub this feature for v1.

4. **doebrite (Echo Dot 3 with clock, 36EBT3).** Thought to be crumpet hardware. If true, this
   port may cover it too. No unit on hand to verify.
