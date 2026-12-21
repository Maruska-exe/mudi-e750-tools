#!/bin/sh
# Remote power-off: the router polls NTFY_CMD_TOPIC and powers off when it
# finds the message OFF_WORD. Works behind CGNAT (no inbound connection).
# Run every 5 minutes from cron.
. /etc/mudi-tools.conf

# Ignore commands during the first ~7 minutes after boot, otherwise an old
# "poweroff" message would switch the router off again right after start.
[ "$(cut -d. -f1 /proc/uptime)" -gt 400 ] || exit 0

curl -s "$NTFY_SERVER/$NTFY_CMD_TOPIC/raw?poll=1&since=6m" \
  | grep -qx "${OFF_WORD:-poweroff}" \
  && ubus call mcu cmd_json '{"poweroff":"1"}'
