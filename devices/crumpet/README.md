# Echo Dot 3rd gen refresh (`crumpet`)

Model C78MP8, MediaTek MT8167, `ro.product.device` = `crumpet`. Supported with Fire OS NS65751.

- **Unlock and root**: the [crumpet bootchain tools][bootchain] (LK fastboot exploit via test pads and
  micro-USB, then RAM-booted TWRP). No BROM exploit needed, but test pads require soldering or pogo pins.
  The installer's `--root-adb` mode
  patches the active boot slot for root adb (USB and Wi-Fi tcp/5555) on stock Fire OS, SELinux enforcing.
- **Install**: `INSTALL=ramdisk`. The root filesystem is squashfs on UBI (read-only), so `scripts/install-system.sh`
  cannot write `/system`. Instead, hassmic's init services are patched into the boot image ramdisk by
  `tools/patch_hassmic_boot.py` in the [bootchain repository][bootchain]. They start two starters in
  `/data/local/hassmic/` (`boot-fw.sh`, `boot-sat.sh`), which hand over to the factory copy in
  `/data/hassmic-factory/` (device.conf `FACTORY_DIR`, written by `scripts/install-system.sh`): from there the Echo
  runs as every other model, with `main.sh`, the firewall, and updates pushed or from Home Assistant.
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
- Give the Echo a fixed address: a DHCP reservation, or once installed, one of its own on the settings page.

### 4. Patch the boot image for hassmic

This patches the boot ramdisk to start hassmic automatically at every boot. Two init services are added:
`hassmic_fw` (firewall, keeps INPUT ACCEPT against Amazon's periodic firewall reloads) and `hassmic_sat`
(stops Alexa, starts the satellite with auto-restart).

Patch the boot image. **Check which slot the Echo boots from first**:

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

Then install the factory copy (it pushes the two starters too, and reboots):

```sh
DEVICE=crumpet scripts/install-system.sh       # hands over to scripts/install-data.sh (INSTALL=ramdisk)
```

The Echo boots dark and silent. After about a minute, hassmic is running: the settings page is at
`http://<echo-ip>:28931/`. Later versions go over Wi-Fi: `DEVICE=crumpet scripts/ota-push.sh <echo-ip>`, or
the update from Home Assistant once a channel is picked on the settings page.

The install adds `ADB_WIFI=1` to `/data/local/hassmic/hassmic.conf` unless the file says otherwise: this model has
no USB port without opening it, and the firewall closes adb over Wi-Fi without that line. Take it out to close it
(then `scripts/adb-wifi.sh <echo-ip>` opens it for 30 minutes).

**Back up `secrets/update.key`**, created by the install: it signs your updates and is how you get adb over
Wi-Fi without Home Assistant.

Echos set up the old way (hassmic from `/data/local/hassmic`, no updates) move over with the same
`scripts/install-system.sh`. The way back: `scripts/install-data.sh --uninstall` (the starters then run the old way).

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

The ramdisk's init services start `/data/local/hassmic/boot-fw.sh` and `boot-sat.sh`. Changing the ramdisk means a
boot partition flash, so those two stay starters: with `/data/hassmic-factory/boot.sh` there they export
`HASSMIC_SYS=/data/hassmic-factory` and hand over to it (`boot.sh firewall`, `boot.sh satellite`), which runs as on
every other model. `/data/hassmic-factory` is root's (755): the daemon's user cannot write it, as it cannot write
`/system` elsewhere. `main.sh` restarts the satellite by init's name for it, `hassmic_sat` here (device.conf
`SAT_SERVICE`). Promoted updates overwrite the factory copy (`sysinstall.sh factory`: no remount, no label).

Without a factory copy the starters fall back to what they did before: firewall `INPUT ACCEPT` and adb on 5555,
hassmic from `/data/local/hassmic/` with auto-restart, no updates.

The light ring's own animations go into `/system/etc/led-resources`, which is on the full SquashFS. So at each boot
`main.sh` mounts an overlay on `/system/etc` with its upper layer in `/data/hassmic-leds` (device.conf `LED_OVERLAY`)
and restarts ledcontroller on top of it. The full set (2422 files) takes about 1.9 MB of `/data` (UBIFS compresses
it; `du` says 9.7 MB). With it, Home Assistant gets the ring as a light with effects. `install-data.sh --uninstall`
unmounts the overlay and removes the folder.

## Differences from donut

| Aspect | donut (D9N29T) | crumpet (C78MP8) |
|---|---|---|
| SoC | MT8516 (arm64 capable) | MT8167 (armv7 only) |
| Unlock | kamakiri bootrom exploit, USB test pads, soldering | LK fastboot, test pads (soldering or pogo pins), micro-USB |
| Root filesystem | ext4 on eMMC, remountable rw | squashfs on UBI, read-only |
| Install method | `install-system.sh` writes `/system` | boot ramdisk patch, factory copy in `/data/hassmic-factory` |
| Firmware file | NS65741, from FTVDB | NS65751, pulled from device |
| Audio/LED/BT hardware | (baseline) | identical |
| Stub libraries | (baseline) | byte-identical |

[bootchain]: https://github.com/razzamatazm/twrp-device-amazon-echo-mt8167
[releases]: https://github.com/razzamatazm/twrp-device-amazon-echo-mt8167/releases
