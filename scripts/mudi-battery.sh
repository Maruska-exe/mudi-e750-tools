#!/bin/sh
# Battery guard (only while discharging), run every 2 minutes from cron:
#   BAT_WARN   normal warning
#   BAT_URGENT urgent warning
#   BAT_LAST   urgent "plug me in now"
#   BAT_OFF    notify and power off (the battery stays healthier and the
#              router shuts down cleanly instead of dying)
# Each warning is sent once per discharge; plugging in re-arms them.
#
# Emergency mode: before the automatic power-off a mark is written to flash.
# If you switch the Mudi on again while it's still below BAT_OFF, it does NOT
# power off again: it says so once, warns at BAT_EMERG+1 % and powers off
# cleanly at BAT_EMERG % (factory cut-off is ~3 %). The mark is removed once
# the battery is charged (on the charger) above BAT_OFF again.
. /usr/lib/mudi-lib.sh

S=$(ubus call mcu status) || exit 0
B=$(jsonfilter -s "$S" -e '@.charge_percent')
C=$(jsonfilter -s "$S" -e '@.charging_status')   # 1 = charging, 0 = on battery
[ -n "$B" ] || exit 0
F=/tmp/mudi_bat
EM=/etc/mudi-bat.emergency      # on flash: survives the power-off

# charged above the auto power-off level again -> emergency mode over.
# Only while charging: a resting battery shows a few % more after power-off
# (voltage recovers), that alone must not end emergency mode.
[ -f $EM ] && [ "$C" = "1" ] && [ "$B" -gt "$BAT_OFF" ] && { rm -f $EM; sync; }

off() {   # notify, write everything to flash, power off
  notify -u "$1"
  sleep 5; sync
  ubus call mcu cmd_json '{"poweroff":"1"}'
  exit 0
}

if [ "$C" = "1" ]; then
  rm -f $F.1 $F.2 $F.3
elif [ -f $EM ]; then             # switched on again in an emergency
  if [ "$B" -le "$BAT_EMERG" ]; then
    off "$(L "Mudi: battery $B %, emergency reserve used up, powering off!" \
             "Mudi: baterie $B %, nouzova rezerva dosla, vypinam se!")"
  elif [ "$B" -le $((BAT_EMERG + 1)) ] && [ ! -f $F.e2 ]; then
    notify -u "$(L "Mudi: battery $B %, I power off at $BAT_EMERG %!" \
                   "Mudi: baterie $B %, na $BAT_EMERG % se vypnu!")" && touch $F.e2
  elif [ ! -f $F.e1 ]; then
    notify -u "$(L "Mudi: emergency mode, battery $B %. I power off at $BAT_EMERG %." \
                   "Mudi: nouzovy rezim, baterie $B %. Vypnu se na $BAT_EMERG %.")" && touch $F.e1
  fi
elif [ "$B" -le "$BAT_OFF" ]; then
  put $EM "$(date +%s)"
  off "$(L "Mudi: battery $B %, powering off! Switch me on again and I run on to $BAT_EMERG %." \
           "Mudi: baterie $B %, vypinam se! Kdyz me zapnes, pojedu do $BAT_EMERG %.")"
elif [ "$B" -le "$BAT_LAST" ] && [ ! -f $F.3 ]; then
  notify -u -b "$(L "Mudi: battery $B %! I power off at $BAT_OFF %, plug me in NOW!" \
                    "Mudi: baterie $B %! Pri $BAT_OFF % se vypnu, dej me hned na nabijecku!")" \
    && touch $F.3 $F.2 $F.1
elif [ "$B" -le "$BAT_URGENT" ] && [ ! -f $F.2 ]; then
  notify -u -b "$(L "Mudi: battery $B %!" "Mudi: baterie $B %!")" && touch $F.2 $F.1
elif [ "$B" -le "$BAT_WARN" ] && [ ! -f $F.1 ]; then
  notify -b "$(L "Mudi: battery $B %, not charging!" "Mudi: baterie $B %, nenabiji se!")" && touch $F.1
fi
