#!/bin/sh
# Remote commands for the router, via ntfy and (optionally) via SMS.
#
#   CMD_INFO   status report (battery, signal, internet, uptime, data, ...)
#   CMD_WHERE  serving cell (MCC-MNC, TAC, CID, eNB) for a rough location
#   CMD_FIX    restart the modem (AT+CFUN=1,1) - the cure for a stuck data link
#   CMD_OFF    power the router off
#   wipe CODE  factory reset (only if WIPE_CODE is set) - erases ALL settings,
#              including the saved SIM PIN, so the SIM locks on the next boot
#
# ntfy: post the word to NTFY_CMD_TOPIC (cron runs this script every minute).
# SMS:  "PASSWORD word" from a number in SMS_CMD_ALLOW. Works even when mobile
#       data is down. The reply comes back by SMS and to NTFY_TOPIC.
#
# Usage: mudi-cmd.sh                   poll ntfy (from cron)
#        mudi-cmd.sh issms NUMBER FILE  exit 0 if FILE is a valid SMS command
#        mudi-cmd.sh sms NUMBER FILE    run an SMS command (called by mudi-sms2ntfy)
. /usr/lib/mudi-lib.sh

PEND=/tmp/mudi_net_pending          # sent by mudi-watchdog once internet works
SMSCNT=$CNT_SMSCMD
CH=ntfy; NUM=; SRC=

CMD_INFO=$(norm "$CMD_INFO"); CMD_WHERE=$(norm "$CMD_WHERE")
CMD_FIX=$(norm "$CMD_FIX");   CMD_OFF=$(norm "$CMD_OFF")
WIPE=$(norm "$WIPE_CODE")

hex() { case $1 in ''|*[!0-9A-Fa-f]*) return 1 ;; esac; }

# ---- data -------------------------------------------------------------------

# serving cell -> C_* variables (Quectel AT+QENG="servingcell", LTE layout)
cell() {
  _q=$(at 'AT+QENG="servingcell"' | grep -m1 servingcell | sed 's/^.*+QENG: *//; s/"//g; s/ //g')
  _o=$IFS; IFS=,; set -- $_q; IFS=$_o
  C_STATE=$2; C_TECH=$3
  C_MCC=; C_MNC=; C_CID=; C_PCI=; C_BAND=; C_TAC=; C_RSRP=; C_RSRQ=; C_SINR=
  if [ "$C_TECH" = LTE ]; then
    C_MCC=$5; C_MNC=$6; C_CID=$7; C_PCI=$8; C_BAND=${10}; C_TAC=${13}
    C_RSRP=${14}; C_RSRQ=${15}; C_SINR=${17}
  fi
}

sigword() {
  int "$1" || { L "unknown" "neznamy"; return; }
  if   [ "$1" -ge -90 ];  then L "excellent" "vyborny"
  elif [ "$1" -ge -100 ]; then L "good" "dobry"
  elif [ "$1" -ge -110 ]; then L "fair" "slaby"
  else L "poor" "velmi slaby"; fi
}

info_collect() {
  S=$(ubus call mcu status 2>/dev/null)
  I_B=$(jsonfilter -s "$S" -e '@.charge_percent' 2>/dev/null)
  I_T=$(jsonfilter -s "$S" -e '@.temperature' 2>/dev/null)
  I_N=$(jsonfilter -s "$S" -e '@.charge_cnt' 2>/dev/null)
  if [ "$(jsonfilter -s "$S" -e '@.charging_status' 2>/dev/null)" = 1 ]
  then I_CH=$(L charging nabiji); else I_CH=$(L "on battery" "na baterii"); fi
  cell
  I_OP=$(at 'AT+COPS?' | sed -n 's/^+COPS: [0-9]*,[0-9]*,"\([^"]*\)".*/\1/p')
  I_P=$(ping -I "$WWAN_DEV" -c 1 -W 3 1.1.1.1 2>/dev/null | sed -n 's/.*time=\([0-9]*\).*/\1/p')
  U=$(cut -d. -f1 /proc/uptime)
  I_UP="$((U % 86400 / 3600)) h $((U % 3600 / 60)) min"
  [ "$U" -ge 86400 ] && I_UP="$((U / 86400)) d $I_UP"
  I_RX=$(( $(cat "/sys/class/net/$WWAN_DEV/statistics/rx_bytes" 2>/dev/null || echo 0) / 1048576 ))
  I_TX=$(( $(cat "/sys/class/net/$WWAN_DEV/statistics/tx_bytes" 2>/dev/null || echo 0) / 1048576 ))
  I_CL=0
  for i in $(iw dev 2>/dev/null | awk '$1 == "Interface" { print $2 }'); do
    I_CL=$((I_CL + $(iw dev "$i" station dump 2>/dev/null | grep -c '^Station')))
  done
  # outages today = watchdog log entries "fail #1" or "IP mismatch" of today
  I_OUT=$(grep -cE "^=== $(date '+%a %b %e') .* (fail #1\$|IP mismatch)" /root/netlog.txt 2>/dev/null)
}

# SMS sent today: via ntfy (mudi-ntfy2sms) and replies to SMS commands.
# Read when the message is written, so it already counts this reply.
sms_line() {
  _a=; _b=
  [ -n "$NTFY_SMS_TOPIC" ] && _a="$(today $CNT_NTFY2SMS)/$SMS_MAX $(L sent odeslano)"
  [ -n "$SMS_CMD_PASS" ] && _b="$(today $SMSCNT)/$SMS_CMD_MAX $(L replies odpovedi)"
  [ -n "$_a$_b" ] || return 0
  echo "✉️ $(L "SMS today" "SMS dnes"): $_a${_a:+${_b:+, }}$_b"
}

info_full() {
  if [ "$C_TECH" = LTE ]
  then NET="$I_OP, LTE B$C_BAND, $(L signal signal) $(sigword "$C_RSRP") (RSRP $C_RSRP, RSRQ $C_RSRQ, SINR $C_SINR)"
  else NET="$(L "no LTE service" "bez LTE signalu") (${C_STATE:-?})"; fi
  if [ -n "$I_P" ]; then IN="OK, $(L "ping" "odezva") $I_P ms"; else IN=$(L "DOWN" "NEFUNGUJE"); fi
  echo "🔋 $(L Battery Baterie): $I_B % ($I_CH), $I_T C, $I_N $(L cycles cyklu)"
  echo "📶 $NET"
  echo "🌐 Internet: $IN"
  echo "⏱️ $(L Uptime Bezi): $I_UP"
  echo "📊 $(L "Data since boot" "Data od startu"): ↓ $I_RX MB / ↑ $I_TX MB"
  echo "📱 $(L "Wi-Fi clients" "Pripojeno zarizeni"): $I_CL"
  echo "⚠️ $(L "Outages today" "Vypadky dnes"): ${I_OUT:-0}"
  sms_line
}

info_short() {
  if [ -n "$I_P" ]; then IN="OK ${I_P}ms"; else IN=$(L DOWN NEJDE); fi
  printf 'Mudi: bat %s%% %s, %sC | LTE B%s RSRP %s | net %s | up %s' \
    "$I_B" "$I_CH" "$I_T" "${C_BAND:-?}" "${C_RSRP:-?}" "$IN" "$I_UP"
}

# cell -> G_LAT G_LON G_RNG from the offline database (mudi-celldb.sh).
# 1. the same cell (same TAC preferred), 2. another sector of the same site:
#    CID = eNB * 256 + sector, and all sectors of an eNB share the mast (G_SIB=1)
locate() {
  G_LAT=; G_LON=; G_RNG=; G_ADDR=; G_SIB=
  [ -s "$CELL_DB" ] || return 1
  _l=$(awk -F, -v c="$1" -v a="$2" -v e="$(($1 / 256))" \
    '$2 == c { if ($1 == a) { y = $0; exit } if (x == "") x = $0; next }
     s == "" && int($2 / 256) == e { s = $0 }
     END { if (y != "") print "C," y; else if (x != "") print "C," x; else if (s != "") print "S," s }' "$CELL_DB")
  [ -n "$_l" ] || return 1
  _o=$IFS; IFS=,; set -- $_l; IFS=$_o
  [ "$1" = S ] && G_SIB=1
  G_LAT=$4; G_LON=$5; G_RNG=$6
  # optional reverse geocoding: Nominatim sees only these coordinates
  [ -n "$GEOCODE_URL" ] || return 0
  _j=$(curl -sf -m 15 -A "mudi-e750-tools (github.com/Maruska-exe/mudi-e750-tools)" \
    "$GEOCODE_URL/reverse?format=jsonv2&lat=$G_LAT&lon=$G_LON&zoom=17&accept-language=$MSG_LANG") || return 0
  _r=$(jsonfilter -s "$_j" -e '@.address.road' 2>/dev/null)
  _s=$(jsonfilter -s "$_j" -e '@.address.suburb' 2>/dev/null)
  for k in city town village municipality; do
    _c=$(jsonfilter -s "$_j" -e "@.address.$k" 2>/dev/null); [ -n "$_c" ] && break
  done
  [ "$_s" = "$_c" ] && _s=
  for p in "$_r" "$_s" "$_c"; do [ -n "$p" ] && G_ADDR="${G_ADDR:+$G_ADDR, }$p"; done
  return 0
}

maplink() { printf 'https://osm.org/?mlat=%s&mlon=%s#map=16/%s/%s' "$G_LAT" "$G_LON" "$G_LAT" "$G_LON"; }

where_full() {
  if [ "$C_TECH" != LTE ] || ! hex "$C_CID" || ! hex "$C_TAC"; then
    L "No LTE cell right now (${C_STATE:-?})" "Ted neni LTE bunka (${C_STATE:-?})"; return
  fi
  _cid=$((0x$C_CID)); _tac=$((0x$C_TAC))
  if [ -n "$G_LAT" ]; then
    echo "📍 $(L Approx. Priblizne): ${G_ADDR:-$G_LAT, $G_LON} (±${G_RNG:-?} m)"
    [ -n "$G_SIB" ] && echo "   ($(L "from another sector of the same mast" "podle jineho sektoru stejneho stozaru"))"
    echo "🗺️ $(maplink)"
  elif [ -s "$CELL_DB" ]; then
    echo "📍 $(L "This cell is not in the database" "Tahle bunka neni v databazi")"
  fi
  echo "📡 $(L Cell Bunka): $C_MCC-$C_MNC, TAC $_tac, CID $_cid"
  echo "eNB $((_cid / 256)), $(L sector sektor) $((_cid % 256)), PCI $C_PCI, LTE B$C_BAND, RSRP $C_RSRP"
  [ -n "$G_LAT" ] || echo "$(L "Look up: opencellid.org (MCC/MNC/TAC/CID) or cellmapper.net (eNB)" \
                              "Dohledani: opencellid.org (MCC/MNC/TAC/CID) nebo cellmapper.net (eNB)")"
  return 0
}

where_short() {
  if [ "$C_TECH" != LTE ] || ! hex "$C_CID" || ! hex "$C_TAC"; then
    printf 'Mudi: %s (%s)' "$(L "no LTE cell" "neni LTE bunka")" "${C_STATE:-?}"; return
  fi
  _cid=$((0x$C_CID))
  if [ -n "$G_LAT" ]; then
    printf 'Mudi: %s %s (+-%sm%s) %s' "$(L approx. cca)" "${G_ADDR:-$G_LAT,$G_LON}" "${G_RNG:-?}" \
      "${G_SIB:+, $(L "same mast" "stejny stozar")}" "$(maplink)" | ascii
    return
  fi
  _nd=; [ -s "$CELL_DB" ] && _nd=": $(L "cell not in DB" "bunka neni v DB") |"
  printf 'Mudi%s cell %s-%s TAC %s CID %s eNB %s/%s B%s RSRP %s' "$_nd" "$C_MCC" "$C_MNC" \
    "$((0x$C_TAC))" "$_cid" "$((_cid / 256))" "$((_cid % 256))" "$C_BAND" "$C_RSRP"
}

# ---- replies ------------------------------------------------------------------

# SMS reply (only for SMS commands), limited to SMS_CMD_MAX per day
sms_reply() {
  [ "$CH" = sms ] || return 0
  _d=$(date +%Y%m%d); _n=$(today $SMSCNT)
  if [ "$_n" -ge "$SMS_CMD_MAX" ]; then
    notify "$(L "No SMS reply: daily limit of $SMS_CMD_MAX reached" \
                "SMS odpoved neodeslana: denni limit $SMS_CMD_MAX vycerpan")"
    return 0
  fi
  put $SMSCNT "$_d $((_n + 1))"
  _r=$(sms_send "$NUM" "$1")
  case $_r in
    failed:*) notify "$(L "SMS reply could not be sent" "SMS odpoved se nepodarilo odeslat"): ${_r#failed:}" ;;
    pending)  notify "$(L "SMS reply still not sent after 90 s" "SMS odpoved neodesla ani po 90 s")" ;;
  esac
  return 0
}

help_text() {
  printf '%s: %s, %s, %s, %s' "$(L "Unknown command. Use" "Neznamy prikaz. Pouzij")" \
    "$CMD_INFO" "$CMD_WHERE" "$CMD_FIX" "$CMD_OFF"
}

# ---- commands -------------------------------------------------------------------

run() {  # run FIRSTWORD REST
  if [ ${#WIPE} -ge 6 ] && { [ "$1" = "wipe-$WIPE" ] || [ "$1 $2" = "wipe $WIPE" ]; }; then
    M=$(L "Mudi: WIPING all settings, rebooting to factory state. Bye." \
          "Mudi: MAZU vsechna nastaveni, restart do tovarniho stavu. Sbohem.")
    logger -t mudi-cmd "factory reset requested via $CH"
    sms_reply "$M"; notify -u "$M"
    [ "$CH" = sms ] && sleep 15
    at 'AT+CMGD=1,4' >/dev/null       # SMS kept inside the modem
    sleep 2; sync
    firstboot -y && reboot
    exit 0
  fi
  case $1 in
    "$CMD_INFO")
      info_collect
      sms_reply "$(info_short)"
      notify -b -t "Mudi info$SRC" "$(info_full)" ;;
    "$CMD_WHERE")
      cell
      hex "$C_CID" && hex "$C_TAC" && locate "$((0x$C_CID))" "$((0x$C_TAC))"
      sms_reply "$(where_short)"
      notify -t "$(L "Mudi location" "Mudi poloha")$SRC" "$(where_full)" ;;
    "$CMD_FIX")
      M=$(L "Mudi: restarting the modem" "Mudi: restartuji modem")
      sms_reply "$M"; notify "$M$SRC"
      L "Mudi: modem restarted on command, internet OK" \
        "Mudi: modem restartovan na prikaz, internet OK" > $PEND
      date +%s > /tmp/mudi_net_lastfix   # watchdog: no second restart now
      sleep 3; [ "$CH" = sms ] && sleep 15      # let the reply SMS leave first
      at 'AT+CFUN=1,1' >/dev/null ;;
    "$CMD_OFF")
      M=$(L "Mudi: powering off on command" "Mudi: vypinam se na prikaz")
      sms_reply "$M"; notify -u "$M$SRC"
      sleep 5; [ "$CH" = sms ] && sleep 15
      sync
      ubus call mcu cmd_json '{"poweroff":"1"}'
      exit 0 ;;
    *)
      sms_reply "$(help_text)"; notify "$(help_text)" ;;
  esac
}

# split "word rest of text" and run it
dispatch() {
  _m=$(norm "$1")
  _w=${_m%% *}; _r=${_m#"$_w"}; _r=${_r# }
  run "$_w" "$_r"
}

# valid SMS command? -> sets NUM and SMS_REST
sms_parse() {
  [ -n "$SMS_CMD_PASS" ] && [ -f "$2" ] || return 1
  NUM=$(printf '%s' "$1" | tr -d '+ ')
  _ok=
  for a in $SMS_CMD_ALLOW; do [ "$(printf '%s' "$a" | tr -d '+')" = "$NUM" ] && _ok=1; done
  [ -n "$_ok" ] || return 1
  set -f; set -- $(tr '\n\r' '  ' < "$2"); set +f
  [ "$1" = "$SMS_CMD_PASS" ] || return 1
  shift; SMS_REST="$*"
}

poll() {
  [ -n "$NTFY_CMD_TOPIC" ] || exit 0
  lock cmd
  # right after boot the clock may still be wrong (no RTC, NTP not synced yet)
  UP=$(cut -d. -f1 /proc/uptime)
  [ "$UP" -ge 120 ] || exit 0
  SINCE=/etc/mudi-cmd.since
  J=/tmp/mudi_cmd.json
  # First run, or the file is damaged (a power cut once left it empty and
  # ntfy then returned ALL cached commands): start from "now", never replay.
  S=$(cat $SINCE 2>/dev/null)
  if ! int "$S" || [ "$S" -lt 1000000000 ]; then put $SINCE "$(date +%s)"; exit 0; fi
  curl -sf $CURL_LIM "$NTFY_SERVER/$NTFY_CMD_TOPIC/json?poll=1&since=$S" > $J || exit 0
  NOW=$(date +%s)
  BOOT=$((NOW - UP))
  OLD=0
  while read -r line; do
    [ "$(jsonfilter -s "$line" -e '@.event')" = "message" ] || continue
    T=$(jsonfilter -s "$line" -e '@.time')
    MSG=$(jsonfilter -s "$line" -e '@.message')
    int "$T" || continue
    # saved BEFORE running: a poweroff must never repeat after the next boot
    if [ $((T + 1)) -gt "$S" ]; then S=$((T + 1)); put $SINCE $S; fi
    if [ $((NOW - T)) -gt 600 ]; then OLD=$((OLD + 1)); continue; fi
    # a power-off sent before this boot was meant for the previous run
    _w=$(norm "$MSG")
    if [ "${_w%% *}" = "$CMD_OFF" ] && [ "$T" -lt "$BOOT" ]; then
      notify "$(L "Ignored a power-off sent before this boot" "Ignoruji vypnuti odeslane pred startem")"
      continue
    fi
    dispatch "$MSG" </dev/null
  done < $J
  rm -f $J
  [ $OLD -gt 0 ] && notify "$(L "Ignored $OLD command(s) older than 10 min" \
                                 "Ignoruji prikazy starsi nez 10 min: $OLD")"
  return 0
}

case $1 in
  issms) sms_parse "$2" "$3" ;;
  sms)   sms_parse "$2" "$3" || exit 1
         CH=sms; SRC=" (SMS)"
         dispatch "$SMS_REST" ;;
  *)     poll ;;
esac
