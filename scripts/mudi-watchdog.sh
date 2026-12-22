#!/bin/sh
# Connectivity watchdog + outage logger.
# Every run pings through the modem interface. On failure it logs the state
# of every layer (radio cell, data context, sleep mode, router interface) to
# /root/netlog.txt. After 2 failures in a row (~4 min) it restarts the modem
# with AT+CFUN=1,1 (at most once per 10 min) and sends an ntfy notification
# as soon as the internet is back. Run every 2 minutes from cron.
# Does nothing during the first 5 minutes after boot.
. /usr/lib/mudi-lib.sh

LOG=/root/netlog.txt
CNT=/tmp/mudi_net_fails
LAST=/tmp/mudi_net_lastfix
PEND=/tmp/mudi_net_pending

# The first 5 minutes after boot the modem is still connecting: a failed ping
# then is not an outage (it would count in "outages today" and could even
# restart the modem in the middle of its own start-up).
[ "$(cut -d. -f1 /proc/uptime)" -ge 300 ] || exit 0

for h in 1.1.1.1 9.9.9.9; do
  if ping -I "$WWAN_DEV" -c 2 -W 3 -q $h >/dev/null 2>&1; then
    [ -f $PEND ] && notify "$(cat $PEND)" && rm -f $PEND
    echo 0 > $CNT
    exit 0
  fi
done

N=$(($(cat $CNT 2>/dev/null || echo 0) + 1)); echo $N > $CNT
{
  echo "=== $(date) === fail #$N"
  gl_modem -B "$MODEM_BUS" AT 'AT+QENG="servingcell"'
  gl_modem -B "$MODEM_BUS" AT 'AT+CGPADDR=1'
  gl_modem -B "$MODEM_BUS" AT 'AT+QSCLK?'
  echo "iface up: $(ifstatus "${MODEM_IFACE}_4" | jsonfilter -e '@.up')"
  echo "iface ip: $(ifstatus "${MODEM_IFACE}_4" | jsonfilter -e '@["ipv4-address"][0].address')"
} >> $LOG 2>&1

NOW=$(date +%s); L=$(cat $LAST 2>/dev/null || echo 0)
if [ $N -ge 2 ] && [ $((NOW - L)) -ge 600 ]; then
  echo "$(date) >>> modem restart (AT+CFUN=1,1)" >> $LOG
  L "Mudi: internet outage at $(date +%H:%M), modem restarted" \
    "Mudi: vypadek internetu v $(date +%H:%M), modem restartovan" > $PEND
  echo $NOW > $LAST; echo 0 > $CNT
  gl_modem -B "$MODEM_BUS" AT 'AT+CFUN=1,1'
fi
