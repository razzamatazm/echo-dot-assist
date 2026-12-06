# Guided installation for the Echo Dot 3 refresh (crumpet), run by scripts/setup.sh (bash, from the repository root,
# with device.conf loaded and the helpers of scripts/lib/setup.sh).  The same steps, written out: README.md next to
# this file.  Each step_<id> returns non-zero when it did not finish; the runner then offers retry, skip or quit.
# A step checks first whether its result is there already, so a rerun (or work done by hand) passes through quietly.
#
# Crumpet's root filesystem is squashfs on UBI: /system is truly read-only, so there is no install-system.sh step.
# Instead, hassmic runs from /data/local/hassmic/ and is started by an init service patched into the boot ramdisk
# (patch_hassmic_boot.py).  The unlock and root-adb come from the crumpet bootchain tools, not kamakiri.

BOOTCHAIN=https://github.com/razzamatazm/twrp-device-amazon-echo-mt8167
NDK=toolchain/android-ndk-r21e
NDK_URL=https://dl.google.com/android/repository/android-ndk-r21e-linux-x86_64.zip
# The boot patcher is the bootchain repository's (tools/patch_hassmic_boot.py, Apache-2.0: not copied into this
# repository).  This exact file of it, by commit and checksum, since it writes the boot partition; into toolchain/,
# which is not in git.  Python's standard library only.
PATCHER=toolchain/crumpet/patch_hassmic_boot.py
PATCHER_URL=https://raw.githubusercontent.com/razzamatazm/twrp-device-amazon-echo-mt8167/d5f743bb7dc82d542502cda3e624a974e64f5a4e/tools/patch_hassmic_boot.py
PATCHER_SHA256=30da668f564ec29deba78651452d2e25bae58c32b2d7138c1808dc5f7565e483

STEPS="
tools|Tools on this PC
files|Downloads
root|Root-ADB via bootchain tools
build|Build
network|Lock down, join Wi-Fi
deploy|Deploy and patch boot
"
ROOTED_SKIP="root"     # done on an Echo that is rooted already (scripts/setup.sh asks)
NOTES=(
    "adb over Wi-Fi stays open on this model (ADB_WIFI=1 in /data/local/hassmic/hassmic.conf): it answers only the PC whose adb key the root-adb patch authorized. ADB_WIFI=0 closes it; debug access on the settings page (http://<echo-ip>:28931/) or Home Assistant's switch then opens it for 30 min."
    "Updates: git pull, then scripts/deploy.sh over adb, push devices/crumpet/boot-*.sh again and reboot (no push updates on this model yet: $DDIR/README.md)."
    "More wake words, whisper or sound detection models: the settings page, http://<echo-ip>:28931/ → \"Download from Amazon\"."
    "Music Assistant, Bluetooth speaker: $DDIR/README.md"
)

step_tools() {
    command -v curl > /dev/null || need_tools curl || return 1
    build_mode || return 1
    if [ "$BUILD_MODE" = prebuilt ]; then need_tools adb python3 unzip curl sha256sum || return 1; return 0; fi
    need_tools adb python3 make cc unzip curl sha256sum bc xz || return 1
    space_ahead 500
}

# The boot patcher, where step_deploy runs it from: there already and the file it has to be, or fetched and checked
# (another version of it is never run: moved aside as the firmware files are, scripts/lib/setup.sh need_files).
patcher_fetch() {
    if [ -f $PATCHER ] && ! _good $PATCHER $PATCHER_SHA256; then
        mv $PATCHER $PATCHER.wrong; warn "${PATCHER##*/} is not the file this setup knows (checksum); moved aside to $PATCHER.wrong"
    fi
    [ -f $PATCHER ] && { ok "boot patcher"; return 0; }
    mkdir -p ${PATCHER%/*}
    task "Downloading the boot patcher" sh -c 'curl -fsSL -o "$1.tmp" "$2" &&
        [ "$(sha256sum < "$1.tmp" | cut -c1-64)" = "$3" ] && mv "$1.tmp" "$1"' - $PATCHER $PATCHER_URL $PATCHER_SHA256
}

step_files() {
    # crumpet needs no firmware file when the Echo is already rooted: the build links against its own /system (pulled
    # over adb by deploy.sh) or against stubs (make STUBS=1).  The firmware OTA is not publicly pinned yet.
    patcher_fetch || return 1           # with a release build too: the last step needs it either way
    [ "$BUILD_MODE" = prebuilt ] && return 0
    if [ -x $NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/clang ]; then ok "Android NDK r21e"; else
        mkdir -p toolchain
        need_space $NDK_MB "The Android NDK" || return 1
        TASK_NOTE="du -h toolchain/ndk.zip | cut -f1" task "Downloading Android NDK r21e (1 GB)" curl -fsSL -o toolchain/ndk.zip $NDK_URL &&
            task "Unpacking the NDK" unzip -q -o toolchain/ndk.zip -d toolchain && rm -f toolchain/ndk.zip || return 1
    fi
    kernel_tools
}

step_root() {
    # the crumpet bootchain tools handle everything: unlock, persistent bootchain patch, and root-adb.  The micro-USB
    # port is under the rubber base pad (no soldering).  The setup waits here for root adb, however the user got there.
    if [ -z "$DRY" ] && adb_is device; then
        local uid
        uid=$(ashell id -u 2>/dev/null | tr -d '\r\n')
        [ "$uid" = 0 ] && { ok "root adb"; return 0; }
    fi
    tell "" \
        "Unlock and root the Echo with the crumpet bootchain tools:" \
        "  $BOOTCHAIN" \
        "" \
        "The USB port is under the rubber base pad (micro-USB data cable)." \
        "To enter Fastboot: hold the Action button while plugging in power." \
        "" \
        "Run the installer in Root-ADB mode:" \
        "  ./install-crumpet.sh --root-adb           (Linux/macOS)" \
        "  .\\Install-Crumpet.ps1 -RootAdb            (Windows)" \
        "" \
        "When it finishes, the Echo reboots into Fire OS with root adb."
    todo "Press Enter once the Echo is on adb with root (adb shell id says uid=0)"
    [ -n "$DRY" ] && return 0
    wait_adb device || return 1
    local uid
    uid=$(ashell id -u 2>/dev/null | tr -d '\r\n')
    [ "$uid" = 0 ] || { fail "adb shell id -u says $uid, not 0: root-adb is not installed"; return 1; }
    ok "root adb"
    warn "Do not set the Echo up with the Alexa app."
}

step_build() {
    if [ "$BUILD_MODE" = prebuilt ]; then task "Downloading the release build of this commit" build_binaries || return 1
    else task "Building" build_binaries || return 1; fi
    wait_adb device || return 1
    task "Checking the Echo's firmware" sh -c 'out=$(scripts/probe.sh) && echo "$out" && ! echo "$out" | grep -q DIFFERENT' ||
        { fail "the Echo runs another firmware than $FIRMWARE_ID: the libraries do not match"; return 1; }
}

step_network() {
    wait_adb device || return 1
    task "Copying hassmic to the Echo" scripts/deploy.sh || return 1
    network_lock && network_wifi
}

step_deploy() {
    local name ip tok
    wait_adb device || return 1

    # deploy.sh pushes binaries, scripts and device.conf to /data/local/hassmic
    task "Deploying hassmic" scripts/deploy.sh || return 1

    # hassmic.conf is what both boot services look for (without it they do nothing: stock behaviour).  On the models
    # that install to /system install-system.sh writes it; deploy.sh does not, so here.  Never over one that is there:
    # it holds what the owner set (ARGS, PROTO, ADB_WIFI).  Decided by the Echo's word, as deploy.sh does, not by
    # adb's exit status; no word at all (adb gone for a moment) is no answer, and then nothing is written.
    # ADB_WIFI=1 goes in with it: adb over Wi-Fi stays open on this model (why: boot-fw.sh).  One that is there and
    # says nothing about ADB_WIFI gets the line too, as artifacts.sh adds its own: those are the Echos set up when
    # the boot scripts still opened the port themselves, and they would lose their only way in at the next boot.
    # Any ADB_WIFI line that is there, ADB_WIFI=0 too, is the owner's and stays.
    task "Writing hassmic.conf" sh -c '
        C=/data/local/hassmic/hassmic.conf
        have=$(adb shell "if [ ! -f $C ]; then echo NONE; elif grep -q \"^ADB_WIFI=\" $C; then echo HAVE; else { echo; echo ADB_WIFI=1; } >> $C && echo ADDED; fi" | tr -d "\r")
        case "$have" in
        HAVE)  echo "hassmic.conf is there: kept"; exit 0;;
        ADDED) echo "hassmic.conf is there: kept, ADB_WIFI=1 added (it had no ADB_WIFI line; ADB_WIFI=0 closes adb over Wi-Fi)"; exit 0;;
        NONE)  ;;
        *)     echo "no answer from the Echo: $have"; exit 1;;
        esac
        printf "ARGS=\"%s\"\nADB_WIFI=1\n" "$1" > "$2/hassmic.conf" &&
        adb push "$2/hassmic.conf" $C' - "$DEFAULT_ARGS" "$OUT" || return 1

    # the boot-fw.sh and boot-sat.sh scripts that the patched boot ramdisk starts
    task "Pushing boot scripts" sh -c '
        adb push devices/crumpet/boot-fw.sh /data/local/hassmic/boot-fw.sh &&
        adb push devices/crumpet/boot-sat.sh /data/local/hassmic/boot-sat.sh &&
        adb shell chmod 755 /data/local/hassmic/boot-fw.sh /data/local/hassmic/boot-sat.sh' || return 1

    # patch the active boot partition's ramdisk to add the hassmic init service.  The boot image is on NAND (MTD),
    # and different units may boot from slot_a or slot_b: the script reads /proc/cmdline to find the active slot.
    info "Patching the boot image to start hassmic at boot."
    info "This reads the active boot partition, adds an init service, and flashes it back."
    if [ -n "$DRY" ]; then
        ok "boot image patch (dry run)"
    else
        local serial
        serial=$(adb get-serialno 2>/dev/null | tr -d '\r\n')

        # check whether the boot image is already patched (board name contains HM)
        local suffix mtd_line mtd_idx board_name
        suffix=$(ashell "cat /proc/cmdline" | tr ' ' '\n' | sed -n 's/^slot_suffix=//p' | tr -d '\r\n')
        [ -n "$suffix" ] || { fail "could not determine boot slot from /proc/cmdline"; return 1; }
        mtd_line=$(ashell "grep '\"boot${suffix}\"' /proc/mtd" | tr -d '\r\n')
        mtd_idx=$(echo "$mtd_line" | cut -d: -f1 | sed 's/mtd//')
        [ -n "$mtd_idx" ] || { fail "boot${suffix} not found in /proc/mtd"; return 1; }
        board_name=$(ashell "dd if=/dev/mtd/mtd${mtd_idx} bs=1 skip=48 count=16 2>/dev/null" | tr -d '\0\r\n')
        if echo "$board_name" | grep -q 'HM'; then
            ok "boot image already patched ($board_name)"
        else
            info "Active slot: ${suffix} (boot${suffix}, mtd${mtd_idx})"
            patcher_fetch || return 1       # the Downloads step may have been skipped
            task "Patching boot image" python3 $PATCHER \
                --serial "$serial" --execute || return 1
        fi
    fi

    info "Rebooting..."
    adb reboot 2>/dev/null
    [ -n "$DRY" ] || sleep 15
    wait_adb device "" 60 120 || return 1

    # wait for hassmic to come up (boot-sat.sh starts it once the mixer and Alexa triggers fire)
    waitfor "Waiting for the satellite to start|Satellite started" satellite_running "" 60 180 &&
        task "Checking it stays up" stays_up ||
        { [ -n "$DRY" ] || { info "end of its log:"; ashell tail -8 /data/local/hassmic/boot.log | sed 's/^/    /'; }; return 1; }

    fixed_ask
    fixed_set || warn "the fixed address was not set; set it on the settings page (System, Network address)"

    [ -n "$DRY" ] && return 0
    name=$(ashell "grep -o 'name: .* (node' /data/local/hassmic/boot.log" | tail -1 | sed 's/^name: //; s/ (node$//')
    ip=$(ashell ifconfig $WLAN | sed -n 's/.*inet addr:\([0-9.]*\).*/\1/p')
    tok=$(ashell "grep -o 'SP:0[A-Z0-9]*' /data/local/hassmic/boot.log" | tail -1)
    printf 'SAT_NAME=%q\nSAT_IP=%q\nSAT_TOKEN=%q\n' "$name" "$ip" "$tok" > $OUT/setup.env
}
