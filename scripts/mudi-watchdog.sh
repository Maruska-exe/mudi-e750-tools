#!/bin/sh
# Connectivity watchdog + outage logger.
# 1) Stale IP check: after a radio drop the modem re-dials and gets a NEW
#    address from the operator, but the router keeps using the old one - it
#    looks online, yet nothing gets through (seen in a real outage: modem
#    10.1.194.13, router 10.130.164.174). GL's own check_ip would catch this,
#    but its monitor never runs when a SIM PIN is set. When the two addresses
#    differ, udhcpc is told to release and get a new lease (signals USR2 +
#    USR1) - about 2 seconds, the interface stays. (Don't use ifup on the _4
#    interface: it is created by GL's qcm script and simply disappears.)
# 2) Every run pings through the modem interface. On failure it logs the state
# of every layer (radio cell, data context, sleep mode, router interface) to
# /root/netlog.txt. After 2 failures in a row (~2 min) it restarts the modem
# with AT+CFUN=1,1 (at most once per 10 min; with no signal at all only after
# ~15 min) and sends an ntfy notification as soon as the internet is back,
# with the time span and the cause (no signal / signal but no data).
# Run every minute from cron.
# 3) At the first failure / stale IP it also saves the recent system log
#    lines (modem, netifd, udhcpc, kernel) into netlog.txt - the RAM log is
#    gone after some hours, this copy stays. netlog.txt is capped at 256 kB.
# 4) A short outage that heals by itself is reported too.
# Does nothing during the first 5 minutes after boot.
. /usr/lib/mudi-lib.sh

LOG=/root/netlog.txt
CNT=/tmp/mudi_net_fails
LAST=/tmp/mudi_net_lastfix
PEND=/tmp/mudi_net_pending
RENEW=/tmp/mudi_net_lastrenew
FSTART=/tmp/mudi_net_failstart     # HH:MM when the current outage began
NOSIG=/tmp/mudi_net_nosignal       # outage had a moment with no network at all
RSTD=/tmp/mudi_net_restarted       # modem was restarted during this outage
RAT=/tmp/mudi_net_restart_at       # fail count at the last restart

# copy the recent system log about the modem into netlog.txt (flash), so it
# survives. Only modem/network lines - no Wi-Fi clients, logins, DHCP of LAN.
snapshot() {
  echo "--- system log (last lines about the modem) ---"
  logread 2>/dev/null | grep -E 'netifd|udhcpc|mwan3|kernel|modem|mudi' | tail -n 80
  echo "--- end of system log ---"
}

# keep netlog.txt below 256 kB (drop the oldest half)
cap_log() {
  [ "$(wc -c < $LOG 2>/dev/null || echo 0)" -gt 262144 ] || return 0
  tail -c 131072 $LOG > $LOG.tmp && mv $LOG.tmp $LOG
}
IFACE4=${MODEM_IFACE}_4

# release + new DHCP lease, the interface itself stays up
renew() {
  P=$(cat "/var/run/udhcpc-$WWAN_DEV.pid" 2>/dev/null)
  int "$P" && kill -0 "$P" 2>/dev/null || return 1
  kill -USR2 "$P"; sleep 2; kill -USR1 "$P"
}

# The first 5 minutes after boot the modem is still connecting: a failed ping
# then is not an outage (it would count in "outages today" and could even
# restart the modem in the middle of its own start-up).
[ "$(cut -d. -f1 /proc/uptime)" -ge 300 ] || exit 0
lock watchdog

# ---- 1) stale IP ------------------------------------------------------------
# +CGPADDR: 1,"10.1.194.13,42.0.16..."  -> first field = IPv4 of the modem
MIP=$(at 'AT+CGPADDR=1' | sed -n 's/^+CGPADDR: *[0-9]*,"\([0-9.]*\)[,"].*/\1/p' | head -n 1)
case $MIP in *.*.*.*.*|0.0.0.0) MIP= ;; esac          # not an IPv4 / no address
IIP=$(ifstatus "$IFACE4" 2>/dev/null | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null)
if [ -n "$MIP" ] && [ -n "$IIP" ] && [ "$MIP" != "$IIP" ]; then
  NOW=$(date +%s); R=$(cat $RENEW 2>/dev/null || echo 0)
  if [ $((NOW - R)) -ge 300 ]; then                  # at most once per 5 min
    echo "$NOW" > $RENEW
    if renew; then
      { echo "=== $(date) === IP mismatch: modem $MIP, router $IIP >>> DHCP renew"; snapshot; } >> $LOG
      cap_log
      L "Mudi: stale IP at $(date +%H:%M) (modem got a new one), address renewed" \
        "Mudi: router mel v $(date +%H:%M) starou IP (modem dostal novou), adresa obnovena" > $PEND
      exit 0        # next run checks the result; the modem restart stays as a backup
    fi
    echo "=== $(date) === IP mismatch: modem $MIP, router $IIP >>> renew FAILED (no udhcpc)" >> $LOG
  fi
fi

# ---- 2) ping, log, modem restart ----------------------------------------------

for h in 1.1.1.1 9.9.9.9; do
  if ping -I "$WWAN_DEV" -c 2 -W 3 -q $h >/dev/null 2>&1; then
    if [ -f $PEND ]; then              # stale IP fixed by the renew above
      notify "$(cat $PEND)" && rm -f $PEND $FSTART $NOSIG $RSTD $RAT
    elif [ -f $FSTART ]; then          # an outage just ended
      T="$(cat $FSTART)-$(date +%H:%M)"
      if [ -f $NOSIG ]; then W=$(L " (no signal)" " (bez signalu)")
      else W=$(L " (signal OK, no data)" " (signal byl, data nesla)"); fi
      if [ -f $RSTD ]; then
        M=$(L "Mudi: internet outage $T, modem restarted$W" "Mudi: vypadek internetu $T, modem restartovan$W")
      else
        M=$(L "Mudi: short internet outage $T, recovered by itself$W" "Mudi: kratky vypadek internetu $T, obnovil se sam$W")
      fi
      notify "$M" && rm -f $FSTART $NOSIG $RSTD $RAT
    fi
    echo 0 > $CNT
    exit 0
  fi
done

# N = failed runs in this outage (not reset by a modem restart, so one outage
# is one "fail #1" in the log and counts once in "outages today")
N=$(($(cat $CNT 2>/dev/null || echo 0) + 1)); echo $N > $CNT
[ -f $FSTART ] || date +%H:%M > $FSTART
Q=$(gl_modem -B "$MODEM_BUS" AT 'AT+QENG="servingcell"')
# SEARCH = no network found, LIMSRV = only a foreign network (emergency calls)
case $Q in
  *'"SEARCH"'*|*'"LIMSRV"'*) SIG=0; touch $NOSIG ;;
  *'"servingcell"'*)        SIG=1 ;;
  *)                        SIG=1 ;;   # unknown: behave as before
esac
{
  echo "=== $(date) === fail #$N"
  echo "$Q"
  gl_modem -B "$MODEM_BUS" AT 'AT+CGPADDR=1'
  gl_modem -B "$MODEM_BUS" AT 'AT+QSCLK?'
  S=$(ifstatus "$IFACE4" 2>/dev/null)
  echo "iface up: $(jsonfilter -s "$S" -e '@.up' 2>/dev/null || echo missing)"
  echo "iface ip: $(jsonfilter -s "$S" -e '@["ipv4-address"][0].address' 2>/dev/null || echo missing)"
  [ $N -eq 1 ] && snapshot
} >> $LOG 2>&1
cap_log

# Modem restart: with signal after 2 failed runs (~2 min). Without signal a
# restart rarely helps (there is simply no network here), so only after 15
# runs (~15 min) - still done, because a modem can also get stuck searching.
# Never more often than once per 10 min.
NEED=2; [ $SIG = 0 ] && NEED=15
R=$(cat $RAT 2>/dev/null); int "$R" || R=0
NOW=$(date +%s); L=$(cat $LAST 2>/dev/null || echo 0)
if [ $((N - R)) -ge $NEED ] && [ $((NOW - L)) -ge 600 ]; then
  if [ $SIG = 0 ]; then W="no signal"; else W="signal OK"; fi
  echo "$(date) >>> modem restart (AT+CFUN=1,1), $W" >> $LOG
  echo $NOW > $LAST; echo $N > $RAT; touch $RSTD
  gl_modem -B "$MODEM_BUS" AT 'AT+CFUN=1,1'
fi
