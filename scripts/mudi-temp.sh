#!/bin/sh
# Temperature guard: one warning at TEMP_WARN, one urgent at TEMP_CRIT.
# Both re-arm only after cooling below TEMP_RESET (hysteresis, no spam).
# Run every 2 minutes from cron.
. /etc/mudi-tools.conf

T=$(ubus call mcu status | jsonfilter -e '@.temperature')
T=${T%.*}                 # "33.7" -> "33" (shell compares integers only)
[ -n "$T" ] || exit 0

W=/tmp/mudi_temp_warn
K=/tmp/mudi_temp_crit
URL="$NTFY_SERVER/$NTFY_TOPIC"

if [ "$T" -ge "${TEMP_CRIT:-51}" ] && [ ! -f $K ]; then
  curl -s -H "Priority: urgent" -d "Mudi: $T C! Unplug the charger!" "$URL" >/dev/null \
    && touch $K $W
elif [ "$T" -ge "${TEMP_WARN:-45}" ] && [ ! -f $W ]; then
  curl -s -d "Mudi: battery at $T C, getting hot" "$URL" >/dev/null && touch $W
elif [ "$T" -lt "${TEMP_RESET:-40}" ]; then
  rm -f $W $K
fi
