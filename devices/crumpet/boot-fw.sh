#!/system/bin/sh
# Firewall service for crumpet, started by init (init.hassmic.rc in the boot ramdisk) at "on boot": what "main.sh
# firewall" is on the models that install to /system.  It keeps the egress lock up: "lockdown.sh watch" loads the
# rules, looks at every one of them again every 5 s (stock's firewall.sh flushes them at sys.boot_completed), stops
# the daemons that phone home and runs the adb gate.
# The gate is told to keep adb over Wi-Fi open on this model: the setup writes ADB_WIFI=1 into hassmic.conf.  Two
# things differ from the models where it is closed at every boot.  The bootchain's root adb keeps adb's key check
# (patch_fireos_root_adb.py: seed-adb.sh puts the one PC key given at the patch into /data/misc/adb/adb_keys, "ADB
# key auth remains enabled"), so port 5555 answers that PC and not, as kamakiri's root does, whoever reaches the Echo.
# And nothing else gets in when hassmic does not start: the 30 min window is asked for through hassmic (the settings
# page, Home Assistant's switch), scripts/adb-wifi.sh needs the update key on /system that this model cannot write,
# and USB is the port under the base, out of reach once the Echo is in use.  ADB_WIFI=0 (or no such line) closes it
# at every boot, as elsewhere.  lockdown.sh's log line "a root shell for everyone on the network, no password" is
# the other models'.
# Not here: push updates (main.sh ota_watch), which need that same key on /system.
D=/data/local/hassmic
CONF=$D/hassmic.conf
LOG=$D/boot.log
[ -f $CONF ] || exit 0
# lockdown.sh reads ADB_WIFI from this file, and root sources it (boot-sat.sh): nobody but root may write it.  "adb
# push" leaves it writable for everyone, and hassmic faces the network (main.sh does the same on the other models).
chown root:root $CONF; chmod 644 $CONF
# every line with when it was written, as main.sh's: seconds since boot (nothing sets the clock for root here)
stamped() { while IFS= read -r l; do read -r u _ < /proc/uptime; echo "boot+$u $l"; done; }
# appended, never truncated: hassmic and boot-sat.sh write the same file, and boot-sat.sh rotates it
sh $D/lockdown.sh watch 2>&1 | stamped >> $LOG
