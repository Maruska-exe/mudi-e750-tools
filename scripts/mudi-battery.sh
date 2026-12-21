#!/bin/sh
# Battery guard: warn at BAT_WARN %, notify and power off at BAT_OFF %.
# Only acts while discharging. Run every 5 minutes from cron.
. /etc/mudi-tools.conf

S=$(ubus call mcu status) || exit 0
B=$(jsonfilter -s "$S" -e '@.charge_percent')
C=$(jsonfilter -s "$S" -e '@.charging_status')   # 1 = charging, 0 = on battery
[ -n "$B" ] || exit 0

if [ "$C" = "1" ]; then
  rm -f /tmp/mudi_bat_warned
elif [ "$B" -le "${BAT_OFF:-10}" ]; then
  curl -s -d "Mudi: battery $B %, powering off" "$NTFY_SERVER/$NTFY_TOPIC" >/dev/null
  sleep 5
  ubus call mcu cmd_json '{"poweroff":"1"}'
elif [ "$B" -le "${BAT_WARN:-20}" ] && [ ! -f /tmp/mudi_bat_warned ]; then
  curl -s -d "Mudi: battery $B %, not charging!" "$NTFY_SERVER/$NTFY_TOPIC" >/dev/null \
    && touch /tmp/mudi_bat_warned
fi
