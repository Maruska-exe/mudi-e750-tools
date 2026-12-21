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
if [ -n "$NEWCONF" ]; then
  echo ">>> NOW EDIT /etc/mudi-tools.conf (ntfy topics, modem names) <<<"
  echo ">>> Nothing will notify you until you do.                      <<<"
fi
echo "Remove any feature you don't want from $CRON (System -> Scheduled Tasks in LuCI)."
