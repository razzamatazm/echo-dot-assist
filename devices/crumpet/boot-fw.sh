#!/system/bin/sh
# Firewall service for crumpet, started by init (init.hassmic.rc in the boot ramdisk) at "on boot": what "main.sh
# firewall" is on the models that install to /system.  It keeps the egress lock up: "lockdown.sh watch" loads the
# rules, looks at every one of them again every 5 s (stock's firewall.sh flushes them at sys.boot_completed), stops
# the daemons that phone home and runs the adb gate.  That gate matters here more than anywhere: the unlock's root adb
# asks for no key, and stock opens port 5555 at every boot, so without it every boot ends with a root shell for
# whoever reaches the Echo on the network.  Closed at every boot; open for 30 min when asked for through hassmic
# (the settings page, Home Assistant's switch), or for good with ADB_WIFI=1 in hassmic.conf (development).
# Not here: push updates (main.sh ota_watch), which need a key on /system that this model cannot write.
D=/data/local/hassmic
CONF=$D/hassmic.conf
LOG=$D/boot.log
[ -f $CONF ] || exit 0
# lockdown.sh reads ADB_WIFI from this file, and that opens a root shell: nobody but root may write it.  "adb push"
# leaves it writable for everyone, and hassmic faces the network (main.sh does the same on the other models).
chown root:root $CONF; chmod 644 $CONF
# every line with when it was written, as main.sh's: seconds since boot (nothing sets the clock for root here)
stamped() { while IFS= read -r l; do read -r u _ < /proc/uptime; echo "boot+$u $l"; done; }
# appended, never truncated: hassmic and boot-sat.sh write the same file, and boot-sat.sh rotates it
sh $D/lockdown.sh watch 2>&1 | stamped >> $LOG
