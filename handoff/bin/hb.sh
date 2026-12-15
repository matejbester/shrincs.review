#!/bin/bash
# hb.sh LSE-1 LSE-2 ...: heartbeat leases every 10 minutes (run in the background). Keeps a lease through gateway
# errors (504) and drops it once it is no longer active (fulfilled, released, expired).
: "${SR:?set SR}"
LEASES="$*"; D="$(dirname "$0")"
while [ -n "$LEASES" ]; do
  sleep 600; KEEP=""
  for L in $LEASES; do
    LINE=$(bash "$D/api.sh" POST "/leases/$L/heartbeat" '{}' | python3 -I -c '
import sys,json
t=sys.stdin.read(); body,_,c=t.rpartition("\n[HTTP")
try: d=json.loads(body)
except Exception: print("PARSE-ERROR", c.strip()); sys.exit()
print(d.get("state"), d.get("signal"), "[HTTP"+c.strip(), d.get("error",""))')
    echo "$(date -u +%H:%M:%S) $L $LINE"; set -- $LINE
    if { [ "$1" = active ] && [ "$2" = continue ]; } || [ "$1" = PARSE-ERROR ]; then KEEP="$KEEP $L"; else echo "STOPPED $L: $LINE"; fi
  done
  LEASES="$KEEP"
done
