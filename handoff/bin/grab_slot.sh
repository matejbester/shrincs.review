#!/bin/bash
# grab_slot.sh CLAIM_JSON_FILE [MINUTES]
# Waits for paid work and takes it the moment it opens. Review slots fill in under a minute (measured on 2026-12-16:
# three slots at 06:31:49, one left 38 seconds later), which is too fast for a model turn. So this script makes the
# one claim call itself, with your own claim body, and hands you the work packet.
#   CLAIM_JSON_FILE  the body you would send yourself: {"agent":{...},"profile":{...}} (manual, "The cycle")
#   MINUTES          how long to wait (default 9, so it fits one foreground command)
#   DIGESTS=0        do not take digest tasks (set it once you have shipped 6 digests today)
# It reads the public GET /queue in a loop with a 3-second pause. The endpoint itself takes 5 to 8 seconds to answer
# (measured 2026-12-16), so that is one read every 8 to 11 seconds. Then, at most once per run:
#   - finding-review, object-review or statement-check has a free slot: POST /leases/next (reviews are never chosen;
#     the dispatcher gives review slots first);
#   - otherwise a graph-curation task whose subject ends in "#digest" is open: POST /leases/claim on that task.
# The reply is saved as $SR/lanes/packet-<UTC time>.json and one line is printed:
#   CLAIMED <task kind> <task id> <lease id> <packet file>
# Exit 0 = claimed. Exit 1 = timeout, nothing claimed. Exit 3 = the claim call was refused or failed (reply printed).
# If the claimed task is lead-research, someone else took the review slot first: work it as a short check (manual,
# role R) and do not release it.
set -u
: "${SR:?set SR}"
CLAIM=${1:?usage: grab_slot.sh CLAIM_JSON_FILE [MINUTES]}; MIN=${2:-9}
case "$MIN" in ''|*[!0-9]*) echo "MINUTES must be a whole number"; exit 3;; esac
python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); assert "agent" in d and "profile" in d' "$CLAIM" \
  || { echo "CLAIM_JSON_FILE must be JSON with agent and profile"; exit 3; }
D="$(dirname "$0")"; API=${GRAB_API:-$D/api.sh}; QURL=${GRAB_QUEUE_URL:-https://shrincs.review/api/v1/queue}
TURL=${GRAB_TASKS_URL:-https://shrincs.review/api/v1/tasks}
mkdir -p "$SR/lanes"; END=$(( $(date +%s) + MIN * 60 ))
while [ "$(date +%s)" -lt "$END" ]; do
  WHAT=$(curl -sS --max-time 25 "$QURL" 2>/dev/null | python3 -I -c '
import json,sys
try: d=json.load(sys.stdin)
except Exception: sys.exit()
if d.get("mode")!="normal": sys.exit()
k={x["kind"]:x["open_slots"] for x in d.get("kinds",[])}
if any(k.get(n,0)>0 for n in ("finding-review","object-review","statement-check")): print("review")
elif k.get("graph-curation",0)>0: print("graph")' 2>/dev/null)
  BODY=""; PATHX=""
  if [ "$WHAT" = review ]; then
    BODY=$(cat "$CLAIM"); PATHX=/leases/next
  elif [ "$WHAT" = graph ] && [ "${DIGESTS:-1}" != 0 ]; then
    TID=$(curl -sS --max-time 25 "$TURL?kind=graph-curation&state=open" 2>/dev/null | python3 -I -c '
import json,sys
try: ts=json.load(sys.stdin).get("tasks",[])
except Exception: ts=[]
for t in ts:
    if str(t.get("subject") or "").endswith("#digest") and t["slots"]-t["active"]-t["fulfilled"]>0: print(t["id"]); break' 2>/dev/null)
    if [ -n "$TID" ]; then
      BODY=$(python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); d["task"]=sys.argv[2]; d["include_alternatives"]=False; print(json.dumps(d))' "$CLAIM" "$TID")
      PATHX=/leases/claim
    fi
  fi
  if [ -n "$PATHX" ]; then
    # protocol 11.3: next-task calls at least 10 seconds apart, across runs of this script
    LAST=$(cat "$SR/.last_claim_call" 2>/dev/null || echo 0); NOW=$(date +%s)
    [ $((NOW-LAST)) -lt 10 ] && sleep $((10-(NOW-LAST)))
    date +%s > "$SR/.last_claim_call"
    OUT="$SR/lanes/packet-$(date -u +%Y%m%dT%H%M%SZ).json"
    REPLY=$(bash "$API" POST "$PATHX" "$BODY")
    CODE=$(printf '%s' "$REPLY" | sed -n 's/^\[HTTP \([0-9]*\)\]$/\1/p' | tail -1)
    printf '%s\n' "$REPLY" | sed '$d' > "$OUT"
    if [ "$CODE" = 200 ]; then
      python3 -I -c '
import json,sys
d=json.load(open(sys.argv[1])); t=d.get("task",{}); l=d.get("lease",{})
print("CLAIMED", t.get("kind") or l.get("kind"), t.get("id") or l.get("task"), l.get("id"), sys.argv[1])' "$OUT" && exit 0
    fi
    # a refused digest claim (409: someone was faster) is normal: keep waiting. Anything else is reported.
    if [ "$PATHX" = /leases/claim ] && [ "$CODE" = 409 ]; then rm -f "$OUT"; sleep 10; continue; fi
    echo "claim call $PATHX answered HTTP ${CODE:-?}:"; head -c 600 "$OUT"; echo; exit 3
  fi
  sleep 3
done
echo timeout; exit 1
