#!/bin/sh
# Removes mudi-e750-tools. Keeps /etc/mudi-tools.conf and /root/netlog.txt.
CRON=/etc/crontabs/root
for s in mudi-battery mudi-temp mudi-display mudi-cmd mudi-celldb mudi-remote-off mudi-watchdog mudi-sms2ntfy mudi-ntfy2sms; do
  sed -i "\|/usr/bin/$s.sh|d" $CRON
  sed -i "\|^/usr/bin/$s.sh\$|d" /etc/sysupgrade.conf
  rm -f "/usr/bin/$s.sh"
done
rm -f /usr/lib/mudi-lib.sh /etc/hotplug.d/iface/99-mudi-qsclk /etc/mudi-bat.emergency
sed -i "\|^/usr/lib/mudi-lib.sh\$|d; \|99-mudi-qsclk|d" /etc/sysupgrade.conf
# switch the OLED custom page off again
ubus call mcu cmd_json '{"display_mask":"1f","custom_en":"0"}' >/dev/null 2>&1
/etc/init.d/cron restart
echo "Removed. Config left in /etc/mudi-tools.conf (delete it yourself if you want)."
