#!/bin/sh
# mudi-e750-tools installer - run on the router as root from the repo folder.
# Safe to run again (it only adds what is missing).
set -e
cd "$(dirname "$0")"

CRON=/etc/crontabs/root
KEEP=/etc/sysupgrade.conf

keep() { grep -qxF "$1" $KEEP 2>/dev/null || echo "$1" >> $KEEP; }

echo "== scripts"
for s in mudi-battery mudi-temp mudi-display mudi-remote-off mudi-watchdog mudi-sms2ntfy mudi-ntfy2sms; do
  cp "scripts/$s.sh" "/usr/bin/$s.sh"
  chmod +x "/usr/bin/$s.sh"
  keep "/usr/bin/$s.sh"
done

echo "== hotplug (modem sleep off)"
cp scripts/99-mudi-qsclk /etc/hotplug.d/iface/99-mudi-qsclk
keep /etc/hotplug.d/iface/99-mudi-qsclk

echo "== config"
if [ ! -f /etc/mudi-tools.conf ]; then
  cp mudi-tools.conf.example /etc/mudi-tools.conf
  # generate long random topic names so nobody has to edit the file
  r() { head -c 12 /dev/urandom | hexdump -v -e '12/1 "%02x"'; }
  sed -i "s|^NTFY_TOPIC=.*|NTFY_TOPIC=mudi-$(r)|" /etc/mudi-tools.conf
  sed -i "s|^NTFY_CMD_TOPIC=.*|NTFY_CMD_TOPIC=mudi-cmd-$(r)|" /etc/mudi-tools.conf
  NEWCONF=1
fi
keep /etc/mudi-tools.conf
keep /etc/mudi-sms2ntfy.seen
keep /etc/mudi-ntfy2sms.allow

echo "== cron"
touch $CRON
# make sure the file ends with a newline before appending
[ -s $CRON ] && [ -n "$(tail -c 1 $CRON)" ] && echo >> $CRON
add() { grep -qF "$2" $CRON || echo "$1 $2" >> $CRON; }
add "*/5 * * * *" /usr/bin/mudi-battery.sh
add "*/2 * * * *" /usr/bin/mudi-temp.sh
add "* * * * *"   /usr/bin/mudi-display.sh
add "*/5 * * * *" /usr/bin/mudi-remote-off.sh
add "*/2 * * * *" /usr/bin/mudi-watchdog.sh
add "* * * * *"   /usr/bin/mudi-sms2ntfy.sh
add "* * * * *"   /usr/bin/mudi-ntfy2sms.sh   # inactive until NTFY_SMS_TOPIC is set
/etc/init.d/cron enable
/etc/init.d/cron restart

echo
echo "Done."
[ -n "$NEWCONF" ] && echo "A new config with random ntfy topics was created: /etc/mudi-tools.conf"
echo
echo "Your ntfy topics - subscribe to them in the ntfy app, keep them SECRET:"
grep -E '^NTFY_(TOPIC|CMD_TOPIC|SMS_TOPIC)=' /etc/mudi-tools.conf
echo "  NTFY_TOPIC     = notifications (battery, temperature, outages, SMS)"
echo "  NTFY_CMD_TOPIC = post the OFF_WORD here to power the router off"
echo "Remove any feature you don't want from $CRON (System -> Scheduled Tasks in LuCI)."
