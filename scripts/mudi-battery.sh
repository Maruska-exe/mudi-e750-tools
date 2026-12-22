#!/bin/sh
# Battery guard (only while discharging), run every 2 minutes from cron:
#   BAT_WARN   normal warning
#   BAT_URGENT urgent warning
#   BAT_LAST   urgent "plug me in now"
#   BAT_OFF    notify and power off (the battery stays healthier and the
#              router shuts down cleanly instead of dying)
# Each warning is sent once per discharge; plugging in re-arms them.
. /usr/lib/mudi-lib.sh

S=$(ubus call mcu status) || exit 0
B=$(jsonfilter -s "$S" -e '@.charge_percent')
C=$(jsonfilter -s "$S" -e '@.charging_status')   # 1 = charging, 0 = on battery
[ -n "$B" ] || exit 0
F=/tmp/mudi_bat

if [ "$C" = "1" ]; then
  rm -f $F.1 $F.2 $F.3
elif [ "$B" -le "$BAT_OFF" ]; then
  notify -u "$(L "Mudi: battery $B %, powering off!" "Mudi: baterie $B %, vypinam se!")"
  sleep 5; sync
  ubus call mcu cmd_json '{"poweroff":"1"}'
elif [ "$B" -le "$BAT_LAST" ] && [ ! -f $F.3 ]; then
  notify -u -b "$(L "Mudi: battery $B %! I power off at $BAT_OFF %, plug me in NOW!" \
                    "Mudi: baterie $B %! Pri $BAT_OFF % se vypnu, dej me hned na nabijecku!")" \
    && touch $F.3 $F.2 $F.1
elif [ "$B" -le "$BAT_URGENT" ] && [ ! -f $F.2 ]; then
  notify -u -b "$(L "Mudi: battery $B %!" "Mudi: baterie $B %!")" && touch $F.2 $F.1
elif [ "$B" -le "$BAT_WARN" ] && [ ! -f $F.1 ]; then
  notify -b "$(L "Mudi: battery $B %, not charging!" "Mudi: baterie $B %, nenabiji se!")" && touch $F.1
fi
