#!/system/bin/sh
# Satellite service for crumpet, started by init (init.hassmic.rc in the boot ramdisk) once audio is ready: what
# "main.sh satellite" is on the models that install to /system, cut down to what runs from /data.
# Stops Alexa and the daemons that phone home, starts avahi and hassmic with auto-restart.
# Watches for artifact installs, restart and reboot requests (a subset of main.sh's ota_watch), and every 10 s for
# what main.sh's netwatch looks at: the log's size, the firewall rules, Amazon's Wi-Fi manager.
# Not here: push updates, the Wi-Fi switch of the settings page (wifi.sh requests), plugins (their launcher, plugrun,
# has not been tried on this model's kernel: hassmic runs without it, so it has none).
D=/data/local/hassmic
CONF=$D/hassmic.conf
LOG=$D/boot.log
[ -f $CONF ] || exit 0
. $D/device.conf || exit 1
# Root runs what this file says: nobody else may write it ("adb push" leaves it writable for everyone; boot-fw.sh
# does the same, whichever of the two runs first)
chown root:root $CONF; chmod 644 $CONF
. $CONF                 # ARGS, PROTO: main.sh's header lists them

# Every line of the log with when it was written, as main.sh's: seconds since boot (nothing sets the clock for root
# here; hassmic stamps its own lines)
say() { read -r u _ < /proc/uptime; echo "boot+$u $*"; }
stamped() { while IFS= read -r l; do say "$l"; done; }
# boot.log is appended to by several long-lived processes (hassmic, the firewall watcher, the loop below), all through
# ">>", i.e. O_APPEND.  So it is rotated by copy + truncate: their next write lands at the new end.  One old copy kept.
LOG_MAX=1048576
rotate_log() {
    [ "$(wc -c < $LOG 2>/dev/null || echo 0)" -gt $LOG_MAX ] || return 0
    cp $LOG $LOG.1 && : > $LOG && echo "== log rotated, previous part in $LOG.1"
}

{
    rotate_log
    echo "== satellite start, uptime $(cut -d. -f1 /proc/uptime)s, from $D"
    # the cloud daemons that were not up yet at "on boot", when boot-fw.sh's watcher stopped the rest; the firewall
    # itself is that watcher's (two runs building the chain at once interleave their rules)
    sh $D/lockdown.sh services
    # Stop Alexa
    sh $D/alexa-off.sh
    [ -n "$UX_SERVICE" ] && stop $UX_SERVICE
} 2>&1 | stamped >> $LOG

# Setup state dir
mkdir -p $D/state && chown $DAEMON_USER $D/state

# Generate avahi service file and restart avahi.  The same arguments as the daemon below: the file names the protocol
$D/hassmic -P ${PROTO:-esphome} $ARGS -S > /tmp/hassmic.service 2>/dev/null
mkdir -p /data/misc/avahi/services
cp /tmp/hassmic.service /data/misc/avahi/services/hassmic.service
stop avahi-daemon 2>/dev/null; pkill avahi-daemon 2>/dev/null; sleep 1
(setsid avahi-daemon --no-drop-root --no-proc-title > /dev/null 2>&1 &)

READ_AS="$D/runas -r 3990 $DAEMON_USER $DAEMON_GROUPS"
export READ_AS DAEMON_USER

# Background watcher for artifact installs, restarts, and reboots
(
    n=0 fwmiss=0 miss=0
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

        # the rest every 10 s, as main.sh's netwatch
        n=$((n + 1)); [ $((n % 5)) = 0 ] || continue
        rotate_log
        # The firewall rules are boot-fw.sh's, and that service can fail without anyone noticing (on the Echo 2 it hung
        # at its start and there was no lock for the whole boot, main.sh fwcheck).  So this one looks too, with the
        # same check: wrong twice in a row means the watcher is not doing its job, and init starts it again (its own
        # stop-then-start, so no second run builds the chain beside the first).
        if fwwrong=$(sh $D/lockdown.sh check); then fwmiss=0
        else
            fwmiss=$((fwmiss + 1))
            if [ $fwmiss -ge 2 ]; then
                fwmiss=0
                echo "== firewall rules wrong on two looks 10 s apart ($fwwrong): the firewall service is not doing its job, restarted"
                setprop ctl.restart hassmic_fw
            fi
        fi
        # Amazon's wifisvc runs HTTP connectivity tests against AWS hosts.  Behind the egress lock they always fail, and
        # it then tears the Wi-Fi link down and rebuilds it (main.sh netwatch, on donut: ~100 s after boot, link gone
        # for 193 s, and again later).  It is only needed to bring the link up: wpa_supplicant and dhcpcd keep it up.
        # So stop it once there is an address, and let it run again only if the address stays away for a minute.
        if a=$(ifconfig $WLAN 2>/dev/null | sed -n 's/.*inet addr:\([0-9.]*\).*/\1/p'); [ -n "$a" ]; then
            miss=0
            [ -n "$WIFI_SERVICE" ] && [ "$(getprop init.svc.$WIFI_SERVICE)" = running ] &&
                { sleep 5; stop $WIFI_SERVICE; echo "netwatch: link up, $WIFI_SERVICE stopped"; }
        else
            miss=$((miss + 1))
            # no saved network: nothing for wifisvc to bring up
            [ $miss -ge 6 ] && [ -n "$WIFI_SERVICE" ] && [ "$(getprop init.svc.$WIFI_SERVICE)" != running ] &&
                [ "$(sh $D/wifi.sh saved 2>/dev/null)" != 0 ] &&
                { start $WIFI_SERVICE; echo "netwatch: no address for 60 s, $WIFI_SERVICE started"; miss=0; }
        fi
    done
) 2>&1 | stamped >> $LOG &

# Run hassmic with auto-restart.  AIPC refuses uid 0, so as the stock Alexa client's user (device.conf).  Real group
# 3990: hassmic creates its outgoing sockets under it, and lockdown.sh lets that group alone reach any address.
# -P: the protocol by name even when it is the default (scripts/lib/setup.sh satellite_running looks for it).
while true; do
    $D/runas -r 3990 $DAEMON_USER $DAEMON_GROUPS $D/hassmic -P ${PROTO:-esphome} $ARGS >> $LOG 2>&1
    say "hassmic exited rc=$?, restart in 3 s" >> $LOG
    sleep 3
done
