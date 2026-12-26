#!/bin/sh
# mudi-e750-tools installer - run on the router as root from the repo folder.
# Safe to run again: it also upgrades an older installation (new scripts,
# new config settings appended, your values kept).
set -e
cd "$(dirname "$0")"

CRON=/etc/crontabs/root
KEEP=/etc/sysupgrade.conf
CONF=/etc/mudi-tools.conf
SCRIPTS="mudi-battery mudi-temp mudi-display mudi-cmd mudi-watchdog mudi-sms2ntfy mudi-ntfy2sms"

keep() { grep -qxF "$1" $KEEP 2>/dev/null || echo "$1" >> $KEEP; }

echo "== scripts"
cp scripts/mudi-lib.sh /usr/lib/mudi-lib.sh
keep /usr/lib/mudi-lib.sh
for s in $SCRIPTS; do
  cp "scripts/$s.sh" "/usr/bin/$s.sh"
  chmod +x "/usr/bin/$s.sh"
  keep "/usr/bin/$s.sh"
done
cp scripts/mudi-celldb.sh /usr/bin/mudi-celldb.sh   # run by hand, no cron
chmod +x /usr/bin/mudi-celldb.sh
keep /usr/bin/mudi-celldb.sh
# replaced by mudi-cmd.sh
if [ -f /usr/bin/mudi-remote-off.sh ]; then
  rm -f /usr/bin/mudi-remote-off.sh
  sed -i '\|^/usr/bin/mudi-remote-off.sh$|d' $KEEP
fi

echo "== hotplug (modem sleep off)"
cp scripts/99-mudi-qsclk /etc/hotplug.d/iface/99-mudi-qsclk
keep /etc/hotplug.d/iface/99-mudi-qsclk

echo "== config"
if [ ! -f $CONF ]; then
  cp mudi-tools.conf.example $CONF
  # generate long random topic names so nobody has to edit the file
  r() { head -c 12 /dev/urandom | hexdump -v -e '12/1 "%02x"'; }
  sed -i "s|^NTFY_TOPIC=.*|NTFY_TOPIC=mudi-$(r)|" $CONF
  sed -i "s|^NTFY_CMD_TOPIC=.*|NTFY_CMD_TOPIC=mudi-cmd-$(r)|" $CONF
  NEWCONF=1
else
  # upgrade: keep the old power-off word, append settings the file lacks
  if ! grep -q '^CMD_OFF=' $CONF && grep -q '^OFF_WORD=' $CONF; then
    echo "CMD_OFF=$(sed -n 's/^OFF_WORD=\([^ #]*\).*/\1/p' $CONF)" >> $CONF
  fi
  grep -E '^[A-Z_]+=' mudi-tools.conf.example | while IFS= read -r l; do
    grep -q "^${l%%=*}=" $CONF || { echo "$l" >> $CONF; echo "   added ${l%%=*}"; }
  done
fi
chmod 600 $CONF
for f in $CONF /etc/mudi-cells.csv /etc/mudi-ntfy2sms.count /etc/mudi-smscmd.count /etc/mudi-sms2ntfy.seen /etc/mudi-ntfy2sms.allow /etc/mudi-ntfy2sms.since /etc/mudi-cmd.since; do
  keep $f
done

echo "== system log in RAM: at least 512 kB (~1 day of modem messages)"
LS=$(uci -q get system.@system[0].log_size)
if [ -z "$LS" ] || [ "$LS" -lt 512 ] 2>/dev/null; then
  uci set system.@system[0].log_size=512 && uci commit system
  /etc/init.d/log restart >/dev/null 2>&1    # note: clears the current RAM log once
fi

echo "== cron"
touch $CRON
# make sure the file ends with a newline before appending
[ -s $CRON ] && [ -n "$(tail -c 1 $CRON)" ] && echo >> $CRON
sed -i '\|/usr/bin/mudi-remote-off.sh|d' $CRON
sed -i 's|^\*/5 \* \* \* \* /usr/bin/mudi-battery.sh|*/2 * * * * /usr/bin/mudi-battery.sh|' $CRON
sed -i 's|^\*/2 \* \* \* \* /usr/bin/mudi-watchdog.sh|* * * * * /usr/bin/mudi-watchdog.sh|' $CRON
add() { grep -qF "$2" $CRON || echo "$1 $2" >> $CRON; }
add "*/2 * * * *" /usr/bin/mudi-battery.sh
add "*/2 * * * *" /usr/bin/mudi-temp.sh
add "* * * * *"   /usr/bin/mudi-display.sh
add "* * * * *"   /usr/bin/mudi-cmd.sh
add "* * * * *"   /usr/bin/mudi-watchdog.sh
add "* * * * *"   /usr/bin/mudi-sms2ntfy.sh
add "* * * * *"   /usr/bin/mudi-ntfy2sms.sh   # inactive until NTFY_SMS_TOPIC is set
/etc/init.d/cron enable
/etc/init.d/cron restart

. $CONF
echo
echo "Done."
[ -n "$NEWCONF" ] && echo "A new config with random ntfy topics was created: $CONF"
echo
echo "Your ntfy topics - subscribe to them in the ntfy app, keep them SECRET:"
grep -E '^NTFY_(TOPIC|CMD_TOPIC|SMS_TOPIC)=' $CONF
echo "  NTFY_TOPIC     = notifications (battery, temperature, outages, SMS)"
echo "  NTFY_CMD_TOPIC = commands: ${CMD_INFO:-info} ${CMD_WHERE:-where} ${CMD_FIX:-fix} ${CMD_OFF:-poweroff}"
echo "Remove any feature you don't want from $CRON (System -> Scheduled Tasks in LuCI)."
