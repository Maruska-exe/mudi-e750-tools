#!/bin/sh
# Temperature guard, run every 2 minutes from cron. All warnings are sent once
# and re-arm only after the temperature moved back (hysteresis, no spam).
#   hot:  TEMP_WARN warning, TEMP_CRIT urgent      (re-arm below TEMP_RESET)
#   cold: TEMP_COLD warning, TEMP_FREEZE urgent    (re-arm above TEMP_COLD_RESET)
# Li-ion cells tolerate discharging below 0 C, but CHARGING below 0 C plates
# lithium metal on the anode - permanent capacity loss and a safety risk.
# The sensor sits inside the case, so the air outside is even colder.
. /usr/lib/mudi-lib.sh

S=$(ubus call mcu status) || exit 0
V=$(jsonfilter -s "$S" -e '@.temperature')   # "33.7" - shown in messages
C=$(jsonfilter -s "$S" -e '@.charging_status')
T=${V%.*}                 # "33.7" -> "33" (shell compares integers only)
[ -n "$T" ] || exit 0
F=/tmp/mudi_temp

if [ "$T" -ge "$TEMP_CRIT" ] && [ ! -f $F.crit ]; then
  notify -u -b "$(L "Mudi: $V C! Unplug the charger!" "Mudi: $V C! Vytahni ho z nabijecky!")" \
    && touch $F.crit $F.warn
elif [ "$T" -ge "$TEMP_WARN" ] && [ ! -f $F.warn ]; then
  notify "$(L "Mudi: battery at $V C, getting hot" "Mudi: baterie ma $V C, je mu horko")" && touch $F.warn
elif [ "$T" -lt "$TEMP_RESET" ]; then
  rm -f $F.warn $F.crit
fi

# charging in frost has its own flag: plugging the charger in AFTER the frost
# warning must still raise the alarm. Re-armed when it stops charging.
[ "$C" = "1" ] || rm -f $F.frzchg
if [ "$T" -le "$TEMP_FREEZE" ]; then
  if [ "$C" = "1" ] && [ ! -f $F.frzchg ]; then
    notify -u "$(L "Mudi: $V C and CHARGING! Unplug it, charging in frost damages the battery!" \
                   "Mudi: $V C a NABIJI SE! Odpoj ho, nabijeni v mrazu nici baterii!")" \
      && touch $F.frzchg $F.freeze $F.cold
  elif [ ! -f $F.freeze ]; then
    notify -u "$(L "Mudi: $V C! Frost - don't charge it, move it somewhere warm!" \
                   "Mudi: $V C! Mraz - nenabijej ho, dej ho do tepla!")" \
      && touch $F.freeze $F.cold
  fi
elif [ "$T" -le "$TEMP_COLD" ] && [ ! -f $F.cold ]; then
  notify "$(L "Mudi: only $V C, it's cold" "Mudi: jen $V C, je mu zima")" && touch $F.cold
elif [ "$T" -ge "$TEMP_COLD_RESET" ]; then
  rm -f $F.cold $F.freeze $F.frzchg
fi
