# mudi-e750-tools shared functions -> /usr/lib/mudi-lib.sh
# Sourced by every mudi-*.sh script. Loads /etc/mudi-tools.conf and fills in
# defaults for settings that an older config file may not have yet.

. /etc/mudi-tools.conf

: "${NTFY_SERVER:=https://ntfy.sh}"
: "${MSG_LANG:=en}"
: "${MODEM_BUS:=1-1.2}" "${MODEM_IFACE:=modem_1_1_2}" "${WWAN_DEV:=wwan0}"
: "${CMD_OFF:=${OFF_WORD:-poweroff}}" "${CMD_INFO:=info}" "${CMD_WHERE:=where}" "${CMD_FIX:=fix}"
: "${BUTTONS:=1}" "${SMS_CMD_MAX:=10}" "${SMS_MAX:=20}"
: "${BAT_WARN:=20}" "${BAT_URGENT:=15}" "${BAT_LAST:=11}" "${BAT_OFF:=10}" "${BAT_EMERG:=3}"
: "${TEMP_WARN:=45}" "${TEMP_CRIT:=51}" "${TEMP_RESET:=40}"
: "${TEMP_COLD:=3}" "${TEMP_FREEZE:=0}" "${TEMP_COLD_RESET:=8}"
: "${CELL_DB:=/etc/mudi-cells.csv}"

# smstools: outgoing -> checked -> sent or failed (file name is kept)
SMS_OUT=/etc/spool/sms/outgoing/$MODEM_BUS
SMS_SENT=/etc/spool/sms/sent/$MODEM_BUS
SMS_FAILED=/etc/spool/sms/failed/$MODEM_BUS
# daily SMS counters live on flash, so a reboot doesn't reset the limits
CNT_NTFY2SMS=/etc/mudi-ntfy2sms.count
CNT_SMSCMD=/etc/mudi-smscmd.count

# L "english text" "czech text" -> prints the one for MSG_LANG
L() { if [ "$MSG_LANG" = cs ]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }

# AT command to the modem, output without CR
at() { gl_modem -B "$MODEM_BUS" AT "$1" 2>/dev/null | tr -d '\r'; }

# ntfy "Actions" header value: [Power off] [Info] buttons that post the
# command words to the command topic (tap -> router gets the command)
buttons() {
  C="$NTFY_SERVER/$NTFY_CMD_TOPIC"
  printf 'http, %s, %s, body=%s, clear=true; http, Info, %s, body=%s, clear=true' \
    "$(L 'Power off' 'Vypnout')" "$C" "$CMD_OFF" "$C" "$CMD_INFO"
}

# notify [-u] [-b] [-t TITLE] MESSAGE   (-u urgent, -b add command buttons)
# Returns non-zero if the message could not be delivered.
notify() {
  _u=; _b=; _t=
  while [ $# -gt 1 ]; do
    case $1 in -u) _u=1 ;; -b) _b=1 ;; -t) _t=$2; shift ;; *) break ;; esac
    shift
  done
  _m=$1
  set -- -sf $CURL_LIM -o /dev/null
  [ -n "$_u" ] && set -- "$@" -H "Priority: urgent"
  [ -n "$_t" ] && set -- "$@" -H "Title: $_t"
  [ -n "$_b" ] && [ "$BUTTONS" = 1 ] && [ -n "$NTFY_CMD_TOPIC" ] && set -- "$@" -H "Actions: $(buttons)"
  printf '%s' "$_m" | curl "$@" --data-binary @- "$NTFY_SERVER/$NTFY_TOPIC"
}

# sms_result FILE SECONDS -> "sent", "failed:<reason>" or "pending"
sms_result() {
  _i=0
  while [ $_i -lt "$2" ]; do
    [ -f "$SMS_SENT/$1" ] && { echo sent; return; }
    if [ -f "$SMS_FAILED/$1" ]; then
      echo "failed:$(sed -n 's/^Fail_reason: //p' "$SMS_FAILED/$1" | head -n 1)"; return
    fi
    sleep 3; _i=$((_i + 3))
  done
  echo pending
}

# sms_send NUMBER TEXT  - plain ASCII reply (GSM 7-bit, 160 chars per part).
# Waits up to 90 s for the result; prints it (see sms_result).
sms_send() {
  _f=mudi_reply_$$_$(date +%s)
  printf 'To: %s\n\n%s\n' "$1" "$2" > "/etc/spool/sms/$_f.tmp" \
    && mv "/etc/spool/sms/$_f.tmp" "$SMS_OUT/$_f" || { echo "failed:spool"; return; }
  sms_result "$_f" 90
}

# integer?
int() { case $1 in ''|-|*[!0-9-]*) return 1 ;; esac; }

# curl limits: when the router looks online but nothing gets through, curl
# would otherwise hang for minutes (and cron would start the next run on top)
CURL_LIM="--connect-timeout 10 -m 20"

# lock NAME: only one instance of a script at a time. A second one started by
# cron while the first is still busy just exits. A lock left behind by a
# killed run (power cut is fine - /tmp is RAM) or held for over 10 minutes
# (something hangs) is taken over, so a stuck run can't block it forever.
lock() {
  _ld=/tmp/mudi-$1.lock
  if ! mkdir $_ld 2>/dev/null; then
    read _lp _lt < $_ld/pid 2>/dev/null
    int "$_lp" && kill -0 "$_lp" 2>/dev/null && int "$_lt" \
      && [ $(($(date +%s) - _lt)) -lt 600 ] && exit 0
    rm -rf $_ld; mkdir $_ld 2>/dev/null || exit 0
  fi
  echo "$$ $(date +%s)" > $_ld/pid
  # only the locking shell removes it, not a background ( ... ) & subshell,
  # which inherits the trap ($$ is the same there, /proc/self is not)
  read _lme _r < /proc/self/stat
  trap '_x=; read _x _r < /proc/self/stat; [ "$_x" = "$_lme" ] && rm -rf $_ld' EXIT
  trap 'exit 1' INT TERM
}

# put FILE VALUE - atomic write (temp + rename) flushed to flash, so a power
# cut leaves either the old or the new value, never an empty file
put() { printf '%s\n' "$2" > "$1.tmp" && mv "$1.tmp" "$1" && sync; }

# UTF-8 Czech/Slovak/German letters -> ASCII (for 160-char GSM SMS),
# anything else non-ASCII is dropped
ascii() {
  sed -e 's/á/a/g;s/č/c/g;s/ď/d/g;s/é/e/g;s/ě/e/g;s/í/i/g;s/ň/n/g;s/ó/o/g;s/ř/r/g;s/š/s/g;s/ť/t/g;s/ú/u/g;s/ů/u/g;s/ý/y/g;s/ž/z/g' \
      -e 's/Á/A/g;s/Č/C/g;s/Ď/D/g;s/É/E/g;s/Ě/E/g;s/Í/I/g;s/Ň/N/g;s/Ó/O/g;s/Ř/R/g;s/Š/S/g;s/Ť/T/g;s/Ú/U/g;s/Ů/U/g;s/Ý/Y/g;s/Ž/Z/g' \
      -e 's/ä/a/g;s/ö/o/g;s/ü/u/g;s/ß/ss/g;s/ľ/l/g;s/ĺ/l/g;s/ô/o/g;s/ŕ/r/g;s/Ä/A/g;s/Ö/O/g;s/Ü/U/g;s/Ľ/L/g' \
  | tr -cd '\11\12\15\40-\176'
}

# today FILE - today's value of a "YYYYMMDD N" counter: 0 if the file is from
# another day or missing; 999 (= limit reached, fail closed) if it is damaged
today() {
  _c=$(cat "$1" 2>/dev/null)
  [ "${_c%% *}" = "$(date +%Y%m%d)" ] || { echo 0; return; }
  _c=${_c#* }
  if int "$_c"; then echo "$_c"; else echo 999; fi
}

# lower-case, trimmed
norm() { printf '%s' "$1" | tr 'A-Z' 'a-z' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//'; }
