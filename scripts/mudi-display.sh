#!/bin/sh
# Shows battery %, temperature and charge cycles on the OLED custom page
# (the last screen - cycle through screens with a short press of the button).
# Run every minute from cron.
. /usr/lib/mudi-lib.sh

S=$(ubus call mcu status) || exit 0
B=$(jsonfilter -s "$S" -e '@.charge_percent')
T=$(jsonfilter -s "$S" -e '@.temperature')
N=$(jsonfilter -s "$S" -e '@.charge_cnt')

# The display wraps every 16 characters -> pad each item to 16 chars.
X=$(printf '%-16s%-16s%s' "$(L Battery Baterie) $B%" "$(L Temp Teplota) ${T}C" "$(L Cycles Cykly) $N")

ubus call mcu cmd_json "{\"display_mask\":\"1f\",\"custom_en\":\"1\",\"content\":\"$X\"}" >/dev/null
