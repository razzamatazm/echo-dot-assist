#!/system/bin/sh
# The ramdisk's rc (twrp-device-amazon-echo-mt8167 tools/patch_hassmic_boot.py) starts this file, and the ramdisk is
# expensive to change (a boot image flash), so this file stays a starter: with a factory copy installed
# (scripts/install-data.sh) it hands over to that copy's boot.sh, which runs as on every other model (main.sh firewall,
# updates pushed and online, promotion).  Without one, the old way below, which is also the way back:
# rm -rf /data/hassmic-factory and reboot.
SYS=/data/hassmic-factory
if [ -f $SYS/boot.sh ] && [ -f /data/local/hassmic/hassmic.conf ]; then
    export HASSMIC_SYS=$SYS
    exec sh $SYS/boot.sh firewall
fi
# --- the old way: hassmic from /data/local/hassmic (scripts/deploy.sh), no updates
# Firewall service for crumpet.  Started by init.hassmic.rc at boot.
# Sets INPUT ACCEPT and keeps it that way (Amazon's firewall service reloads rules periodically).
# Also enables Wi-Fi adb on port 5555.
D=/data/local/hassmic
[ -f $D/hassmic.conf ] || exit 0
iptables -P INPUT ACCEPT 2>/dev/null
setprop service.adb.tcp.port 5555
while true; do
    iptables -P INPUT ACCEPT 2>/dev/null
    sleep 5
done
