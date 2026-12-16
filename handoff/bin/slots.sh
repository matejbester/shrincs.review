#!/bin/bash
# slots.sh: what paid work is open right now. Reads the small public GET /queue (no token needed).
# Prints one line per task kind that has a free slot, lead-research and unsolicited-finding left out, e.g.
#   finding-review tasks=2 slots=3
#   graph-curation tasks=1 slots=1  claim-by-id: TASK-911275 (DIG-core-protocol-0030#digest)
# Prints "none" and exits 1 when nothing but lead-research is open. Exit 2 = the API did not answer.
set -u
Q=$(curl -sS --max-time 15 https://shrincs.review/api/v1/queue 2>/dev/null) || { echo "api-error"; exit 2; }
OUT=$(printf '%s' "$Q" | python3 -I -c '
import json,sys
try: d=json.load(sys.stdin)
except Exception: print("api-error"); sys.exit(2)
if d.get("mode")!="normal": print("mode="+str(d.get("mode")))
for k in d.get("kinds",[]):
    if k["kind"] in ("lead-research","unsolicited-finding") or k["open_slots"]<=0: continue
    print("%s tasks=%d slots=%d" % (k["kind"],k["open_tasks"],k["open_slots"]))
') || { echo "api-error"; exit 2; }
if ! printf '%s\n' "$OUT" | grep -q ' tasks='; then [ -n "$OUT" ] && echo "$OUT"; echo none; exit 1; fi
printf '%s\n' "$OUT" | while read -r line; do
  case "$line" in
    graph-curation*|crosstest-vectors*|refute-attempt*|explainer-module*|crosstest-adapter*)
      kind=${line%% *}
      ids=$(curl -sS --max-time 15 "https://shrincs.review/api/v1/tasks?kind=$kind&state=open" 2>/dev/null | python3 -I -c '
import json,sys
try: ts=json.load(sys.stdin).get("tasks",[])
except Exception: ts=[]
print(", ".join("%s (%s)" % (t["id"], t.get("subject") or t["title"][:40]) for t in ts if t["slots"]-t["active"]-t["fulfilled"]>0 or t["slots"]==0)[:600])')
      echo "$line  claim-by-id: ${ids:-?}";;
    *) echo "$line";;
  esac
done
exit 0
