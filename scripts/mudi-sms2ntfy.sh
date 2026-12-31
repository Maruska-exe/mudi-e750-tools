#!/bin/sh
# Forwards every incoming SMS to ntfy, then marks it as read in the GL UI
# (GL "read" = file moved from incoming/ to storage/). Handles UCS2 messages
# (diacritics) without iconv. Run every minute from cron.
# SMS commands (SMS_CMD_PASS from a number in SMS_CMD_ALLOW) are not
# forwarded - they are handed to mudi-cmd.sh instead.
. /usr/lib/mudi-lib.sh

DIR=/etc/spool/sms/incoming/$MODEM_BUS
STORE=/etc/spool/sms/storage/$MODEM_BUS
SEEN=/etc/mudi-sms2ntfy.seen
TMP=/tmp/mudi_sms2ntfy.txt
URL="$NTFY_SERVER/$NTFY_TOPIC"
lock sms2ntfy

# print one byte given its decimal value
o() { printf "\\$(printf %03o "$1")"; }

# UCS-2 big-endian (stdin) -> UTF-8 (stdout). Surrogate pairs (emoji) -> "?"
ucs2() {
  hexdump -v -e '2/1 "%02x" "\n"' | while read h; do
    [ ${#h} -eq 4 ] || continue
    c=$((0x$h))
    if [ $c -ge 55296 ] && [ $c -le 57343 ]; then [ $c -le 56319 ] && printf '?'
    elif [ $c -lt 128 ]; then o $c
    elif [ $c -lt 2048 ]; then o $((192|(c>>6))); o $((128|(c&63)))
    else o $((224|(c>>12))); o $((128|((c>>6)&63))); o $((128|(c&63)))
    fi
  done
}

touch $SEEN
mkdir -p "$STORE"
for f in "$DIR"/*; do
  [ -f "$f" ] || continue
  n=$(basename "$f")
  grep -qx "$n" $SEEN && continue
  FROM=$(grep -m1 '^From: ' "$f" | cut -d' ' -f2)
  if grep -q '^Alphabet: UCS2' "$f"; then
    # UCS2 text contains NUL bytes, which shell variables silently drop.
    # The body is at the end of the file: take exactly 2*Length bytes.
    LEN=$(grep -m1 '^Length: ' "$f" | cut -d' ' -f2)
    tail -c $((LEN*2)) "$f" | ucs2 > $TMP
  else
    sed '1,/^$/d' "$f" > $TMP
  fi
  # SMS command: mark it done FIRST (a "poweroff" must never repeat after
  # the next boot), then run it. The password is never forwarded to ntfy.
  if [ -n "$SMS_CMD_PASS" ] && /usr/bin/mudi-cmd.sh issms "$FROM" $TMP; then
    echo "$n" >> $SEEN
    mv "$f" "$STORE/"
    sync                          # flash: a power cut must not lose it
    mv $TMP /tmp/mudi_smscmd.txt
    /usr/bin/mudi-cmd.sh sms "$FROM" /tmp/mudi_smscmd.txt
    continue
  fi
  # Send first; only then remember it and mark it read. If sending fails
  # (no internet), the SMS stays unread and is retried next minute.
  curl -sf $CURL_LIM -o /dev/null -H "Title: $(L "SMS from" "SMS od") +$FROM" --data-binary @$TMP "$URL" \
    && echo "$n" >> $SEEN \
    && mv "$f" "$STORE/"
done
rm -f $TMP
