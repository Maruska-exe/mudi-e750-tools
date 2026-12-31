#!/bin/sh
# ntfy -> SMS: post "NUMBER TEXT" to NTFY_SMS_TOPIC and the router sends it
# from its SIM (UTF-8 / diacritics supported). Opt-in: does nothing while
# NTFY_SMS_TOPIC is empty. Every result (sent / refused + reason) is reported
# to NTFY_TOPIC. Run every minute from cron.
. /usr/lib/mudi-lib.sh
[ -n "$NTFY_SMS_TOPIC" ] || exit 0
lock ntfy2sms

WL=/etc/mudi-ntfy2sms.allow          # optional whitelist, one number per line
SINCE=/etc/mudi-ntfy2sms.since
CNT=$CNT_NTFY2SMS                   # on flash: survives a reboot
MAX=$SMS_MAX
OUT=/etc/spool/sms/outgoing/$MODEM_BUS
TMP=/etc/spool/sms/mudi_ntfy2sms.tmp  # same filesystem as OUT -> atomic mv
J=/tmp/mudi_ntfy2sms.json

note() { notify "$1"; }

# right after boot the clock may still be wrong (no RTC, NTP not synced yet)
[ "$(cut -d. -f1 /proc/uptime)" -ge 120 ] || exit 0

# first run or damaged file: only remember "now", never replay old commands
S=$(cat $SINCE 2>/dev/null)
if ! int "$S" || [ "$S" -lt 1000000000 ]; then put $SINCE "$(date +%s)"; exit 0; fi

curl -sf $CURL_LIM "$NTFY_SERVER/$NTFY_SMS_TOPIC/json?poll=1&since=$S" > $J || exit 0
NOW=$(date +%s)

while read -r line; do
  [ "$(jsonfilter -s "$line" -e '@.event')" = "message" ] || continue
  T=$(jsonfilter -s "$line" -e '@.time')
  ID=$(jsonfilter -s "$line" -e '@.id')
  MSG=$(jsonfilter -s "$line" -e '@.message')
  int "$T" || continue
  # each command is processed at most once
  if [ $((T + 1)) -gt "$S" ]; then S=$((T + 1)); put $SINCE $S; fi

  # don't fire a queue of stale SMS after the router was offline for a while
  if [ $((NOW - T)) -gt 600 ]; then note "$(L "SMS NOT SENT: command older than 10 min" "SMS NEODESLANA: prikaz starsi nez 10 min")"; continue; fi

  NUM=$(echo "${MSG%% *}" | tr -d '+')
  # digits only: a line break in the number would slip a second "To:" line
  # into the SMS file and get around the whitelist
  case $NUM in ''|*[!0-9]*)
    note "$(L "SMS NOT SENT: format is NUMBER TEXT" "SMS NEODESLANA: format je CISLO TEXT")"; continue ;;
  esac
  TXT=${MSG#* }
  if [ -n "$SMS_DEFAULT_CC" ] && [ ${#NUM} -le 10 ]; then NUM="$SMS_DEFAULT_CC${NUM#0}"; fi

  # full international numbers only (also blocks premium short codes)
  if ! echo "$NUM" | grep -qE '^[0-9]{11,15}$' || [ "$TXT" = "$MSG" ] || [ -z "$TXT" ]; then
    note "$(L "SMS NOT SENT: format is NUMBER TEXT" "SMS NEODESLANA: format je CISLO TEXT")"; continue
  fi
  if [ -f $WL ] && ! grep -qx "$NUM" $WL; then
    note "$(L "SMS NOT SENT: +$NUM is not whitelisted" "SMS NEODESLANA: +$NUM neni na whitelistu")"; continue
  fi

  D=$(date +%Y%m%d); N=$(today $CNT)
  if [ "$N" -ge "$MAX" ]; then note "$(L "SMS NOT SENT: daily limit of $MAX reached" "SMS NEODESLANA: denni limit $MAX vycerpan")"; continue; fi
  put $CNT "$D $((N + 1))"

  # smstools3 converts UTF-8 to UCS2 by itself when told so in the header
  F=ntfy2sms_$ID
  printf 'To: %s\nAlphabet: UTF-8\n\n%s\n' "$NUM" "$TXT" > $TMP && mv $TMP "$OUT/$F" \
    || { note "$(L "SMS NOT SENT: spool error" "SMS NEODESLANA: chyba fronty")"; continue; }
  # report the real result in the background (smstools: sent/ or failed/)
  (
    R=$(sms_result "$F" 180)
    case $R in
      sent)     note "$(L "SMS to +$NUM sent ($((N + 1))/$MAX today)" "SMS na +$NUM odeslana ($((N + 1))/$MAX dnes)")" ;;
      failed:*) note "$(L "SMS to +$NUM FAILED" "SMS na +$NUM se NEPODARILO odeslat"): ${R#failed:}" ;;
      *)        note "$(L "SMS to +$NUM still queued after 3 min" "SMS na +$NUM je i po 3 min ve fronte")" ;;
    esac
  ) </dev/null >/dev/null 2>&1 &
done < $J
rm -f $J
