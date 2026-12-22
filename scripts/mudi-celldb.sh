#!/bin/sh
# Builds the OFFLINE cell database used by the "where" command, from the
# OpenCelliD export (free account at opencellid.org -> your API token).
# Run it once by hand, and again every few months to refresh it.
# Only LTE cells of your own operator are kept (a few hundred kB).
# The token is asked for interactively, so it never lands in shell history,
# and only the country code (MCC) of the whole export is revealed.
#
# Usage: mudi-celldb.sh [MCC MNC]   (default: operator of the current cell)
. /usr/lib/mudi-lib.sh

MCC=$1; MNC=$2
if [ -z "$MNC" ]; then
  q=$(at 'AT+QENG="servingcell"' | grep -m1 servingcell | sed 's/^.*+QENG: *//; s/"//g; s/ //g')
  o=$IFS; IFS=,; set -- $q; IFS=$o
  [ "$3" = LTE ] && MCC=$5 MNC=$6
fi
int "$MCC" && int "$MNC" || { echo "Unknown operator - run: $0 MCC MNC  (e.g. 230 2)"; exit 1; }

printf 'OpenCelliD API token (input hidden): '
stty -echo 2>/dev/null; read -r TOKEN; stty echo 2>/dev/null; echo
[ -n "$TOKEN" ] || exit 1

GZ=/tmp/mudi_cells.gz
echo "Downloading cells for MCC $MCC ..."
curl -fsSL -m 600 -o $GZ "https://opencellid.org/ocid/downloads?token=$TOKEN&type=mcc&file=$MCC.csv.gz"
if ! gzip -t $GZ 2>/dev/null; then
  echo "Download failed: $(head -c 300 $GZ 2>/dev/null)"
  echo "(wrong token, or the daily download limit was reached - try tomorrow)"
  rm -f $GZ; exit 1
fi

# OpenCelliD columns: radio,mcc,net,area,cell,unit,lon,lat,range,...
# kept as:            area,cell,lat,lon,range
gzip -dc $GZ | awk -F, -v mcc="$MCC" -v mnc="$MNC" \
  '$1 == "LTE" && $2 + 0 == mcc + 0 && $3 + 0 == mnc + 0 \
   { printf "%s,%s,%.5f,%.5f,%d\n", $4, $5, $8, $7, $9 }' > "$CELL_DB.tmp"
rm -f $GZ
N=$(wc -l < "$CELL_DB.tmp")
if [ "$N" -eq 0 ]; then echo "No LTE cells found for $MCC-$MNC."; rm -f "$CELL_DB.tmp"; exit 1; fi
mv "$CELL_DB.tmp" "$CELL_DB" && sync
echo "Saved $N LTE cells of $MCC-$MNC to $CELL_DB ($(du -k "$CELL_DB" | cut -f1) kB)."
