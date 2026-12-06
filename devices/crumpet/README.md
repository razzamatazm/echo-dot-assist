# Echo Dot 3rd gen refresh (`crumpet`)

Model C78MP8, MediaTek MT8167, `ro.product.device` = `crumpet`. Supported with Fire OS NS65751.

- **Unlock and root**: the [crumpet bootchain tools][bootchain] (LK fastboot exploit via test pads and
  micro-USB, then RAM-booted TWRP). No BROM exploit needed, but test pads require soldering or pogo pins.
  The installer's `--root-adb` mode
  patches the active boot slot for root adb (USB and Wi-Fi tcp/5555) on stock Fire OS, SELinux enforcing.
- **Install**: `INSTALL=ramdisk`. The root filesystem is squashfs on UBI (read-only), so `scripts/install-system.sh`
  cannot write `/system`. Instead, hassmic's init services are patched into the boot image ramdisk by
  `tools/patch_hassmic_boot.py` in the [bootchain repository][bootchain], and the binaries and scripts live in
  `/data/local/hassmic/`. Two boot services run from there: `boot-fw.sh` (firewall) and `boot-sat.sh` (satellite).
- **Audio**: Amazon's `mixer` daemon and `libmixerAPI.so` (`micAsr` 16 kHz post-AEC capture; TTS, Music and Earcon
  streams). Wake word: `libpryon.so` with the stock `en-US/ALEXA` model, plus models fetched from Amazon.
- **Hardware**: identical audio/LED/sensor silicon to donut (Echo Dot 3 2018, D9N29T, MT8516):
  - keypad `/dev/input/event3` (`KEY_HELP` action, volume)
  - mute latch in `gpio-privacy`: state in sysfs, events on `/dev/input/event1`; software can set it but not clear it
  - LED ring through `ledctrl` animations (30 volume steps)
  - Bluetooth: MediaTek combo chip on `/dev/stpbt`, H4 framing, owned by `btmanagerd` in stock
  - SoC temperature: thermal zone `mtktscpu`
  - speaker amplifier: TI TAS2770 at i2c 2-0044, same as donut
  - mics: two TI TLV320AIC3101 ADCs at i2c 0-0018 and 0-001a
  - light sensor: TSL2572 at i2c 0-0039

## Install

Plan an evening. Step 1 is the risky one (persistent bootchain patch can brick without BROM recovery).

> **The Echo must be on the latest firmware.** The bootchain exploit targets the newest Fire OS build
> (NS65751). Older firmware versions do not work. If your Echo is not up to date, set it up with the Alexa
> app and let it update before starting.

### Requirements

Besides the general [requirements](../../README.md#requirements):

- An Echo Dot 3rd Gen Refresh (C78MP8), **not** the original 2018 model (`donut`, D9N29T) or the one with the
  clock (`doebrite`, 36EBT3).
- A **micro-USB data cable**. The USB port is under the rubber base pad (peel it up).
- **Test pad access**: soldering wires or a pogo pin jig to the board's test pads for entering LK fastboot.
  See the [bootchain repository][bootchain] for the pad locations and pinout.
- The Echo's own **power adapter** (the Echo takes power from it, not from USB).
- The [crumpet bootchain tools][bootchain]: clone the repository or download the latest
  `crumpet-twrp-fastboot.zip` from its [releases][releases].
- Python 3.9+ with `pyusb` and `keystone-engine` (the installer creates a venv if needed).
- `adb` on PATH.
- On Linux: libusb 1.0 (`sudo apt install libusb-1.0-0`). On macOS: `brew install libusb`.
  On Windows: WinUSB driver for the Fastboot interface (`0BB4:0C01`) via [Zadig](https://zadig.akeo.ie/).
- These files for building (not needed with `PREBUILT=1`):

| File | Source | Notes |
|---|---|---|
| `toolchain/android-ndk-r21e/` | [NDK r21e](https://developer.android.com/ndk/downloads/older_releases#ndk-21e-downloads) | unpack into `toolchain/` |

The firmware libraries are pulled from the Echo itself after root (no separate OTA download needed).

### 1. Unlock, root, back up

**Enter LK fastboot**: connect the test pads (see the [bootchain repository][bootchain] for pad locations),
connect the micro-USB cable to your PC, and power the Echo on. The test pads put the SoC into download mode,
where the bootchain tools exploit LK's fastboot. Your PC should detect the Fastboot USB interface
(`0BB4:0C01`).

From the [bootchain repository][bootchain]:

```sh
# Check that the Echo is in fastboot
python3 tools/run_crumpet_fastboot.py --bundle crumpet-twrp.bin --check

# RAM-boot TWRP (volatile, no NAND writes)
python3 tools/run_crumpet_fastboot.py --bundle crumpet-twrp.bin --execute
```

Wait for TWRP (white ring). `adb devices` shows `0123456789ABCDEF recovery`.

**Back up the NAND** before any writes. This is not optional: the persistent bootchain patch modifies early
boot stages, and there is no BROM recovery path for crumpet.

```sh
python3 tools/backup_device.py --output private-backups/my-dot/
```

**Install persistent bootchain and root-adb** (brick risk: keep power connected, do not interrupt):

```sh
# Linux / macOS
./install-crumpet.sh --root-adb

# Windows (PowerShell)
powershell.exe -NoProfile -File .\Install-Crumpet.ps1 -RootAdb
```

This writes a persistent bootchain patch to `brhgptpl_0` and `tee1`, then patches the active boot slot's
ramdisk for root adb over USB and Wi-Fi. Zero bytes written to system or userdata. SELinux stays enforcing.

Reboot: `adb reboot`. Fire OS starts. Verify root:

```sh
adb shell id    # uid=0(root)
```

If the Echo is on Wi-Fi already, adb is also available over the network:

```sh
adb connect <echo-ip>:5555
```

### 2. Build

Pull the firmware libraries from the Echo (once per firmware version):

```sh
mkdir -p firmware/crumpet/rootfs/system/lib firmware/crumpet/rootfs/system/bin
for f in libmixerAPI.so libpryon.so libasp.so libopus.so libz.so; do
    adb pull /system/lib/$f firmware/crumpet/rootfs/system/lib/
done
adb pull /system/bin/mixer firmware/crumpet/rootfs/system/bin/
```

On a commit GitHub has a build of ([README](../../README.md#install)), none of this is needed: `export PREBUILT=1`.

```sh
make DEVICE=crumpet                # ARM binaries into build/crumpet/
scripts/probe.sh                   # must not list any DIFFERENT library
```

Without the firmware libraries (CI, or no Echo on hand):

```sh
make DEVICE=crumpet STUBS=1        # links against stubs from devices/crumpet/stubs/
```

### 3. Lock down, join Wi-Fi, deploy

In this order, so the lock is on before the Echo sees your network:

```sh
DEVICE=crumpet scripts/deploy.sh                              # pushes binaries and scripts
adb shell sh /data/local/hassmic/lockdown.sh                  # firewall + stops Alexa/telemetry
mkdir -p secrets && printf '%s\n%s\n' 'My SSID' 'my passphrase' > secrets/wifi.conf
scripts/wifi-join.sh                                          # prints the IP address
```

- **Do not reboot before step 4**: the Wi-Fi profile survives a reboot, but the lockdown does not until the
  boot services are installed.
- Give the Echo a fixed address with a DHCP reservation in your router (the settings page's own fixed address
  is not available on this model yet, see "Boot scripts" below).

### 4. Patch the boot image for hassmic

This patches the boot ramdisk to start hassmic automatically at every boot. Two init services are added:
`hassmic_fw` (the egress lock of step 3 at every boot, kept up against Amazon's firewall reloads, and the gate
for adb over Wi-Fi) and `hassmic_sat` (stops Alexa, starts the satellite with auto-restart).

First, push the boot scripts that the init services will run, and write the configuration file both of them
look for (without `hassmic.conf` they do nothing, and the Echo boots as stock; an existing one is kept):

```sh
adb push devices/crumpet/boot-fw.sh devices/crumpet/boot-sat.sh /data/local/hassmic/
adb shell chmod 755 /data/local/hassmic/boot-fw.sh /data/local/hassmic/boot-sat.sh
adb shell '[ -f /data/local/hassmic/hassmic.conf ] || { echo "ARGS=\"\""; echo ADB_WIFI=1; } > /data/local/hassmic/hassmic.conf'
```

Then patch the boot image. **Check which slot the Echo boots from first**:

```sh
adb shell cat /proc/cmdline | grep -o 'slot_suffix=_[ab]'
```

From the [bootchain repository][bootchain], run the boot patcher against the **active** boot partition:

```sh
python3 tools/patch_hassmic_boot.py --serial <adb-serial> --execute
```

The patcher reads the active boot partition, adds `init.hassmic.rc` to the root-adb ramdisk, patches
`install-overlay.sh` to copy it at boot, and appends an `import` to the init.rc overlay. It then erases
the NAND partition and writes the new image with verification.

> **Which partition?** Different units may boot from different slots (slot_a = mtd13, slot_b = mtd15).
> The patcher reads the active slot from `/proc/cmdline` and targets the right MTD device. If the
> auto-detection fails, pass `--partition boot_a` or `--partition boot_b` explicitly.

Reboot:

```sh
adb reboot
```

The Echo boots dark and silent. After about a minute, hassmic is running: the settings page is at
`http://<echo-ip>:28931/`.

**adb over Wi-Fi stays open on this model**: that is the `ADB_WIFI=1` line in `/data/local/hassmic/hassmic.conf`.
The other models close it at every boot, because their root adb asks for no key. Here the bootchain's root adb
keeps adb's key check and answers only the PC whose key it authorized when you ran `--root-adb`, and it is the
one way in that does not depend on hassmic running: USB means getting at the port under the base again, and
`scripts/adb-wifi.sh` does not work here (below). Keep that PC's adb key (`~/.android/adbkey`, unless you gave
the installer another). To close it, set `ADB_WIFI=0`: the port is then shut at every boot and opens for 30
minutes from the settings page (debug access) or with Home Assistant's switch.

**Updates** go over adb: `git pull`, `DEVICE=crumpet scripts/deploy.sh`, push the two boot scripts again as
above, reboot. Push updates (`scripts/ota-push.sh`) and `scripts/adb-wifi.sh` do not work on this model yet:
both check a key that the other models keep on `/system`.

An Echo set up before `hassmic.conf` carried `ADB_WIFI` needs the line before its first reboot with the new boot
scripts, or that reboot closes adb over Wi-Fi:

```sh
adb shell 'grep -q "^ADB_WIFI=" /data/local/hassmic/hassmic.conf || echo ADB_WIFI=1 >> /data/local/hassmic/hassmic.conf'
```

### 5. Adopt in Home Assistant

1. Home Assistant shows a discovered ESPHome device. Otherwise add it by hand: ESPHome, the Echo's IP,
   port 26053, encryption key empty. Home Assistant sets a key by itself.
2. Pick the Assist pipeline in the device's settings.
3. Say "Alexa", ask something.

Home Assistant must reach TCP 26053 on the Echo; the Echo must reach Home Assistant's port 8123. The log is
`/data/local/hassmic/boot.log`.

### 6. Optional: another wake word

The Echo's settings page at `http://<echo-ip>:28931/` has "Download from Amazon" for additional wake words
(Echo, Computer, Amazon, Ziggy in any language), whisper detection, and the newer sound detection model.
Models can also be copied from another Echo through the settings page (Echos page, "Make like this Echo").

### 7. Optional: Music Assistant

Music Assistant finds the Echo by itself (Sendspin player, TCP 28928). With Home Assistant 2026.11 and Music
Assistant 2.10.9 or later it pairs automatically through Home Assistant.

## Boot scripts

Crumpet's init services run from `/data/local/hassmic/` instead of `/system/hassmic/` (the system partition
is read-only squashfs). Two scripts replace the functions of the full `main.sh`/`boot.sh`:

- **`boot-fw.sh`**: runs `lockdown.sh watch`, as donut's firewall service does: the egress lock (Amazon's
  daemons reach local addresses only, the updaters nothing), inbound only on hassmic's ports and, while
  `hassmic.conf` says `ADB_WIFI=1`, adb's, every rule looked at again every 5 seconds because Amazon's
  `firewall.sh` reloads its own.
- **`boot-sat.sh`**: stops Alexa and the daemons that phone home, starts avahi for mDNS, runs hassmic with
  auto-restart (`ARGS` and `PROTO` from `hassmic.conf`), and watches for artifact install requests
  (`state/artifacts/request`), restart requests (`state/restart`), and reboot requests (`state/reboot`).
  Every 10 seconds it also checks the firewall rules (and restarts `hassmic_fw` when they are wrong twice in a
  row), stops Amazon's `wifisvc` once the Echo has an address (behind the lock its connectivity tests fail
  and it tears the link down), and rotates `boot.log` at 1 MB.

These are a subset of the full `main.sh` that donut uses. The difference is that donut's `main.sh` runs
from `/system/hassmic/` (installed by `install-system.sh`), while crumpet's boot scripts run from `/data/`
(pushed in step 4 and started by init services in the boot ramdisk). Not in the subset yet: push updates,
the settings page's Wi-Fi switch and fixed address, plugins.

## Differences from donut

| Aspect | donut (D9N29T) | crumpet (C78MP8) |
|---|---|---|
| SoC | MT8516 (arm64 capable) | MT8167 (armv7 only) |
| Unlock | kamakiri bootrom exploit, USB test pads, soldering | LK fastboot, test pads (soldering or pogo pins), micro-USB |
| Root filesystem | ext4 on eMMC, remountable rw | squashfs on UBI, read-only |
| Install method | `install-system.sh` writes `/system` | boot ramdisk patch, scripts in `/data` |
| Firmware file | NS65741, from FTVDB | NS65751, pulled from device |
| Audio/LED/BT hardware | (baseline) | identical |
| Stub libraries | (baseline) | byte-identical |

[bootchain]: https://github.com/razzamatazm/twrp-device-amazon-echo-mt8167
[releases]: https://github.com/razzamatazm/twrp-device-amazon-echo-mt8167/releases
