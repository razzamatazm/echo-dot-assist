#!/system/bin/sh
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
