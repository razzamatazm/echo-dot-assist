#!/bin/sh
# The installer for models with INSTALL=ramdisk (crumpet): /system is SquashFS on UBI that nothing remounts writable,
# so the factory copy (/system/hassmic everywhere else: boot.sh, main.sh, otatool, update.pub, release.pub, the
# binaries) goes into the root-owned folder device.conf FACTORY_DIR names on /data.  The boot integration is in the boot
# image's ramdisk (an init rc that starts /data/local/hassmic/boot-fw.sh and boot-sat.sh: twrp-device-amazon-echo-mt8167
# tools/patch_hassmic_boot.py); those two are starters that hand over to FACTORY_DIR/boot.sh once it is there.  From
# then on the Echo runs as every other model: main.sh, the firewall, push updates (scripts/ota-push.sh) and online ones,
# each promoted over FACTORY_DIR once it passes its self test (sysinstall.sh factory).
# Trust: the daemon's user cannot write FACTORY_DIR (root's, 755), as it cannot write /system; root over adb can, as
# it can remount /system on the other models.
#   scripts/install-data.sh                 install, then reboot (or, without the ramdisk's rc, start it now: until the
#                                           next boot, which then runs what was there before)
#   scripts/install-data.sh --uninstall     FACTORY_DIR and updates gone: the starters go back to their old way
# ADB_WIFI=1 goes into hassmic.conf unless it says otherwise already: the crumpet has no USB port without opening it
# (test pads), and main.sh's firewall closes adb over Wi-Fi without it.  Take the line out to close it.
set -e
cd "$(dirname "$0")/.."
. scripts/lib/device.sh; device_load adb
. scripts/lib/build.sh
[ "$INSTALL" = ramdisk ] || die "$DEVICE installs with INSTALL=$INSTALL, not this script ($DDIR/README.md)"
F=$FACTORY_DIR
case "$F" in /data/?*) ;; *) die "device.conf FACTORY_DIR must be a folder on /data, is '$F'";; esac
B=/data/local/hassmic
STAGE=/data/local/tmp/hm-install
t() { adb shell "$@"; }
[ "$(adb get-state 2>/dev/null)" = device ] || die "no Echo on adb"
# the ramdisk's rc: without it nothing starts hassmic at boot (the Echo then only runs what was started by hand).  Asked
# of init, not looked for in /*.rc: it has the service once it started it at a boot (the starter's run, with or without
# hassmic.conf), and every boot does.  The file itself was in none of /*.rc on the first unit that had it (2026-12-10)
RC=$(t "getprop init.svc.${SAT_SERVICE:-hassmic}" | tr -d '\r')

# Everything of the old way and of a running satellite, by command line, from a file, and not the adb shell that runs
# it (its command line names the folder too); main.sh's firewall watcher is a shell running lockdown.sh
stopper() {
    cat <<'EOF'
for p in /proc/[0-9]*; do
    n=${p#/proc/}; [ "$n" = $$ ] || [ "$n" = $PPID ] && continue
    c=$(dd if=$p/cmdline bs=4096 count=1 2>/dev/null | tr '\0' ' ')
    case "$c" in *hassmic*) kill $n 2>/dev/null;; esac
done
sleep 1
EOF
}

if [ "$1" = --uninstall ]; then
    t "rm -rf $STAGE; mkdir -p $STAGE"
    stopper > $OUT/stop.sh; adb push $OUT/stop.sh $STAGE/ > /dev/null
    t "sh $STAGE/stop.sh; rm -rf $F $B/ota $STAGE"
    # the light ring's overlay (main.sh led_overlay): lazily off, as ledcontroller may hold files of it, then its layer
    [ -z "$LED_OVERLAY" ] || t "umount -l /system/etc 2>/dev/null; rm -rf $LED_OVERLAY"
    echo "$F removed: the starters run the old way (scripts/deploy.sh puts a hassmic there)"
    if [ -n "$RC" ]; then echo "rebooting"; adb reboot; fi
    exit 0
fi

device_check_firmware warn
build_binaries                      # built here or this commit's release build (PREBUILT, scripts/lib/build.sh)
notice_make                         # NOTICE beside them, as every bundle has it (scripts/lib/device.sh)
mkdir -p secrets
[ -f secrets/update.key ] || { python3 scripts/otatool.py keygen secrets/update.key secrets/update.pub; echo "new update signing key: secrets/update.key (keep it, back it up)"; }

t "rm -rf $STAGE; mkdir -p $STAGE"
# hassmic.rc only for sysinstall.sh's check that the set is whole: a factory copy on /data writes no rc
adb push $(factory_files) $DDIR/hassmic.rc $STAGE/ > /dev/null
t "chmod 755 $STAGE/otatool; HASSMIC_SYS=$F sh $STAGE/sysinstall.sh install $STAGE && touch $STAGE/ok"
t "[ -f $STAGE/ok ]" || { t "rm -rf $STAGE"; die "$F not written (see above); nothing changed"; }

# The starters the ramdisk's rc names, and the config: an Echo set up the old way has one; ADB_WIFI kept as it says
adb push $DDIR/boot-fw.sh $DDIR/boot-sat.sh $B/ > /dev/null
t "chown root:root $B $B/boot-fw.sh $B/boot-sat.sh; chmod 755 $B $B/boot-fw.sh $B/boot-sat.sh"
if ! t "[ -f $B/hassmic.conf ]"; then
    printf 'ARGS="%s"\n' "$DEFAULT_ARGS" > $OUT/hassmic.conf; adb push $OUT/hassmic.conf $B/hassmic.conf > /dev/null
fi
if ! t "grep -q '^ADB_WIFI=' $B/hassmic.conf"; then
    t "echo ADB_WIFI=1 >> $B/hassmic.conf"
    echo "ADB_WIFI=1 added to $B/hassmic.conf: adb over Wi-Fi stays open (no USB port on this model); take it out to close it"
fi
# boot.sh prefers a binary in $B (scripts/deploy.sh test builds): the fresh install wins.  An earlier install's update
# goes too: it would run in place of this one
t "rm -rf $B/ota; rm -f $B/hassmic $B/hassmic.over"

stopper > $OUT/stop.sh; adb push $OUT/stop.sh $STAGE/ > /dev/null
if [ -n "$RC" ]; then
    t "rm -rf $STAGE"
    echo "installed into $F; the boot image's ${SAT_SERVICE:-hassmic} service starts it: rebooting"
    adb reboot; exit 0
fi
# No rc in this boot image: started by hand, as init would, each in a session of its own (adb's ending kills its own)
t "sh $STAGE/stop.sh; rm -rf $STAGE; export HASSMIC_SYS=$F
   setsid sh $F/boot.sh firewall < /dev/null > /dev/null 2>&1 &
   setsid sh $F/boot.sh satellite < /dev/null > /dev/null 2>&1 &
   sleep 1"
echo "installed into $F and started by hand."
echo "This boot image has no hassmic rc: after a reboot nothing starts hassmic.  Add it with the bootchain repository's"
echo "tools/patch_hassmic_boot.py (a boot partition flash, $DDIR/README.md)."
