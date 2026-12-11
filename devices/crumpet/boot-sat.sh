#!/system/bin/sh
# The ramdisk's rc (twrp-device-amazon-echo-mt8167 tools/patch_hassmic_boot.py) starts this file, and the ramdisk is
# expensive to change (a boot image flash), so this file stays a starter: with a factory copy installed
# (scripts/install-data.sh) it hands over to that copy's boot.sh, which runs as on every other model (main.sh satellite,
# updates pushed and online, promotion).  Without one, the old way below, which is also the way back:
# rm -rf /data/hassmic-factory and reboot.
SYS=/data/hassmic-factory
if [ -f $SYS/boot.sh ] && [ -f /data/local/hassmic/hassmic.conf ]; then
    export HASSMIC_SYS=$SYS
    exec sh $SYS/boot.sh satellite
fi
# --- the old way: hassmic from /data/local/hassmic (scripts/deploy.sh), no updates
# Satellite service for crumpet.  Started by init.hassmic.rc once audio is ready.
# Stops Alexa, starts avahi and hassmic with auto-restart.
# Watches for artifact install requests and OTA state files (a subset of main.sh's ota_watch).
D=/data/local/hassmic
[ -f $D/hassmic.conf ] || exit 0
. $D/device.conf || exit 1

# Stop Alexa
sh $D/alexa-off.sh >/dev/null 2>&1
[ -n "$UX_SERVICE" ] && stop $UX_SERVICE

# Setup state dir
mkdir -p $D/state && chown $DAEMON_USER $D/state

# Generate avahi service file and restart avahi
$D/hassmic -S > /tmp/hassmic.service 2>/dev/null
mkdir -p /data/misc/avahi/services
cp /tmp/hassmic.service /data/misc/avahi/services/hassmic.service
stop avahi-daemon 2>/dev/null; pkill avahi-daemon 2>/dev/null; sleep 1
(setsid avahi-daemon --no-drop-root --no-proc-title > /dev/null 2>&1 &)

READ_AS="$D/runas -r 3990 $DAEMON_USER $DAEMON_GROUPS"
export READ_AS DAEMON_USER

# Background watcher for artifact installs, restarts, and reboots
(
    while true; do
        sleep 2
        # Artifact install requests (models copied from other Echos)
        if [ -f $D/state/artifacts/request ]; then
            sh $D/artifact-install.sh $D/state $D && need_restart=1
        fi
        # hassmic asked to restart (wake engine change, etc.)
        if [ -f $D/state/restart ]; then
            rm -f $D/state/restart
            need_restart=1
        fi
        # Reboot request
        if [ -f $D/state/reboot ]; then
            rm -f $D/state/reboot
            reboot
        fi
        if [ -n "$need_restart" ]; then
            pkill -f "$D/hassmic"
            need_restart=
        fi
    done
) &

# Run hassmic with auto-restart
while true; do
    $PLUG $D/runas -r 3990 $DAEMON_USER $DAEMON_GROUPS $D/hassmic > $D/boot.log 2>&1
    sleep 3
done
