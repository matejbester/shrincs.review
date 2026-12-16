#!/bin/bash
# wait_slot.sh [MINUTES]: wait until paid work is open, without spending model time. Checks slots.sh every 20 seconds
# for up to MINUTES (default 9, so it fits one foreground command). Prints the open kinds and exits 0 as soon as there
# are any; prints "timeout" and exits 1 otherwise. 20 seconds keeps well inside the public read limit.
set -u
D="$(dirname "$0")"; END=$(( $(date +%s) + ${1:-9} * 60 ))
while [ "$(date +%s)" -lt "$END" ]; do
  if OUT=$(bash "$D/slots.sh"); then date -u +%H:%M:%S; echo "$OUT"; exit 0; fi
  sleep 20
done
echo timeout; exit 1
