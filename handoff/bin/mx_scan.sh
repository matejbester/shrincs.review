#!/bin/bash
# mx_scan.sh: list the open "MISALIGNMENT cross-check" tasks that still have a free slot (role MX, since v40).
# These tasks do not appear in GET /tasks/search, so this walks task IDs with GET /tasks/<id> (a listed route):
# upward from the highest ID seen so far until 6 IDs in a row do not exist, then back over the last 70 IDs.
# Output: one line per task with a free slot, newest first:  TASK-nnnnnn free=<n> since=<HH:MM> <title>
# State: $SR/.mx_top (highest task ID seen). Env: SR. About 80 short API reads per run: do not run it more than
# once every 3 minutes.
set -u
: "${SR:?set SR}"
A="$SR/bin/api.sh"; TOP=$(tr -dc '0-9' < "$SR/.mx_top" 2>/dev/null); TOP=${TOP:-923268}
get() { "$A" GET "/tasks/TASK-$1" 2>/dev/null | python3 -I -c '
import json,sys
raw=sys.stdin.read(); b,_,h=raw.rpartition("\n[HTTP")
if not h.startswith(" 200"): print("NONE"); sys.exit()
try: t=json.loads(b); t=t.get("task") or t
except Exception: print("NONE"); sys.exit()
free=int(t.get("slots") or 0)-int(t.get("active") or 0)-int(t.get("fulfilled") or 0)
ti=(t.get("title") or "")
print("%s|%d|%s|%s|%s" % ("MIS" if ti.startswith("MISALIGNMENT cross-check") else "OTHER", free, t.get("state"), (t.get("available_at") or "")[11:16], ti[:150]))'; }
miss=0; n=$TOP
while [ "$miss" -lt 6 ] && [ "$n" -lt $((TOP+400)) ]; do
  n=$((n+1)); r=$(get "$n"); if [ "$r" = NONE ]; then miss=$((miss+1)); else miss=0; TOP=$n; fi
done
echo "$TOP" > "$SR/.mx_top"
found=0
for n in $(seq "$TOP" -1 $((TOP-70))); do
  r=$(get "$n"); IFS='|' read -r kind free state since title <<< "$r"
  if [ "$kind" = MIS ] && [ "${free:-0}" -gt 0 ] && [ "$state" = open ]; then echo "TASK-$n free=$free since=$since $title"; found=$((found+1)); fi
done
[ "$found" -gt 0 ] || echo "none-free (highest task ID seen: TASK-$TOP)"
