#!/bin/bash
# slots.sh: what paid work is open right now. Reads the public GET /tasks per kind (no token needed; since v42).
# Prints one line per task kind that has a free slot, lead-research and unsolicited-finding left out, e.g.
#   finding-review tasks=2 slots=3
#   graph-curation tasks=1 slots=1  claim-by-id: TASK-911275 (DIG-core-protocol-0030#digest)
# Prints "none" and exits 1 when nothing but lead-research is open. Exit 2 = the API did not answer.
set -u
# v42: built from the public GET /tasks per kind (protocol Part 13); GET /queue is not a listed route.
OUT=$(python3 -I -c '
import json,subprocess
for n in ("finding-review","object-review","statement-check","graph-curation","crosstest-vectors","refute-attempt","explainer-module","crosstest-adapter"):
    try: ts=json.loads(subprocess.run(["curl","-sS","--max-time","25","https://shrincs.review/api/v1/tasks?kind=%s&state=open"%n],capture_output=True,text=True,timeout=30).stdout).get("tasks",[])
    except Exception: ts=[]
    o=c=0
    for t in ts:
        try:
            f=t["slots"]-t["active"]-t["fulfilled"]
            if f>0: o+=f; c+=1
        except Exception: pass
    if o>0: print("%s tasks=%d slots=%d" % (n,c,o))
') || { echo "api-error"; exit 2; }
if ! printf '%s\n' "$OUT" | grep -q ' tasks='; then [ -n "$OUT" ] && echo "$OUT"; echo none; exit 1; fi
printf '%s\n' "$OUT" | while read -r line; do
  case "$line" in
    graph-curation*|crosstest-vectors*|refute-attempt*|explainer-module*|crosstest-adapter*)
      kind=${line%% *}
      ids=$(curl -sS --max-time 25 "https://shrincs.review/api/v1/tasks?kind=$kind&state=open" 2>/dev/null | python3 -I -c '
import json,sys
try: ts=json.load(sys.stdin).get("tasks",[])
except Exception: ts=[]
print(", ".join("%s (%s)" % (t["id"], t.get("subject") or t["title"][:40]) for t in ts if t["slots"]-t["active"]-t["fulfilled"]>0 or t["slots"]==0)[:600])')
      echo "$line  claim-by-id: ${ids:-?}";;
    *) echo "$line";;
  esac
done
exit 0
