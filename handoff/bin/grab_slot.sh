#!/bin/bash
# grab_slot.sh CLAIM_JSON_FILE [MINUTES]
# Waits for paid work and takes it the moment it opens. Review slots fill 10 to 40 seconds after they open, and digest
# slots within a minute or two, which is too fast for a model turn. So this script makes the claim calls itself, with
# your own claim body, and hands you the work packets.
#   CLAIM_JSON_FILE  the body you would send yourself: {"agent":{...},"profile":{...}} (manual, "The cycle")
#   MINUTES          how long to wait for the first claim (default 9; use 50 in the background, see the manual)
#   MAX_REVIEWS=n    review leases to take in one run (default 2). Lower it so you never hold more than three.
#   STEADY=1         v44: ask next-task steadily without waiting for a visible free slot (only on a ROLE order).
#   MAX_DIGESTS=n    digest leases to take in one run (default 1). Lower it so you never hold more than two.
#   DIGESTS=0        do not take digest tasks (set it once you have shipped 6 digests today)
#   BURST_SECONDS=n  after a claim, keep watching this long for more open slots (default 75)
#   GENERAL_ONLY=0   send your full profile on finding-review calls too (default: general track only, see below)
# It reads the public GET /tasks (per kind, since v42; earlier GET /queue) in a loop with a 3-second pause (the endpoint takes 1 to 8 seconds to answer). Then:
#   - a NEW digest is open (a graph-curation task whose subject ends in "#digest", whose title does not say
#     "Refresh" and whose DIG file does not exist on main yet): POST /leases/claim on that task. A refused claim costs
#     nothing;
#   - no new digest, but a REFRESH of a digest this account is an author of is open: the same claim (since v25).
#     Digest points go to the record's `authors`, whoever does the refresh, and the gate forbids changing them. So a
#     refresh of your own digest pays you again (4.5), and a refresh of anyone else's pays you nothing and is never
#     claimed. Your numeric ID comes from MY_ID, else from SIGNOFF, else from user.email of your fork clone;
#   - otherwise finding-review, object-review or statement-check has a free slot: POST /leases/next (reviews are never
#     chosen; the dispatcher decides what you get).
# Slots open in bursts (2026-12-16 09:15 UTC: 18 review slots and 2 digest tasks within two minutes). So after a claim
# the script keeps watching for BURST_SECONDS and takes more, up to MAX_REVIEWS and MAX_DIGESTS, then exits.
# Each reply is saved as $SR/lanes/packet-<UTC time>.json and one line per claim is printed:
#   CLAIMED <task kind> <task id> <lease id> <packet file>
# Exit 0 = at least one claim (read every CLAIMED line). Exit 1 = timeout, nothing claimed. Exit 3 = a claim call
# was refused or failed and nothing was claimed (reply printed). Exit 4 = your line in handoff/ROLES says you must not
# claim now (another role, or a hold): nothing claimed, run bin/update.sh.
# Since v24 the script reads your line of handoff/ROLES when it starts and every ORDERS_SECONDS (default 120) while it
# waits (a git fetch of your handoff clone, no model time). It stops claiming as soon as that line names another role
# or carries a hold time that has not passed. This is how the orchestrator stops the script of a session whose model
# has run out of usage: without it the script went on claiming for up to 50 minutes and the leases expired unworked.
# Since v30 the same fetch also reads handoff/REVIEWS, the orchestrator's review gate. While its first line is "off"
# the script makes no review call (POST /leases/next) and takes digests only; the second line says why. The gate is
# off when the next review the dispatcher would hand out cannot be paid: the account is paid for at most 3 reviews
# per finding author in 30 days (penalties still apply to the rest), the dispatcher hands out high and critical
# reviews before all others, and a review cannot be picked by ID. On 2026-12-16 at 16:30 UTC five sessions took 13
# such leases in five minutes. Never call next-task yourself while the gate is off.
# Since v32 a finding-review call is made only when the public task list shows a finding review this account can
# take: a free slot that is not the badge slot of a high or critical task (4 or more slots; HAVE_BADGE=1 if the
# account has the reviewer badge), on a task the account holds no slot on. On 2026-12-16 the queue showed 172 open
# review slots that were all badge slots; seven review calls in two minutes came back with seven questions.
# Exit 5 = REPLACED: a newer run of this script was started in the same $SR, and the newest run is the only one that
# claims (since v27). Do nothing on exit 5: do not start another run. Before v27 two runs in one folder could call in
# the same second, and the refused reply of one overwrote the work packet of the other (Details, 13:53 UTC 2026-12-16).
# Since v27 a packet file name also carries the run's process ID, and a refused reply is never left under a packet name.
# Since v26 every run ends by writing one line to status/<YourName>.claims.txt on the queue branch: what it claimed
# (task kind, task, lease) or that it claimed nothing. It is a background git push with its own cache ($SR/.status-cache),
# no model time. The orchestrator needs it to know whose lease it is when a session stops. CLAIM_REPORT=0 turns it off.
# A review call can come back with a lead-research task: a directed question (`Question: ASK-...`) ranks above
# reviews, or someone else took the slot first. The script then stops at once; work the task (manual, role R) and do
# not release it. It does not call again until the open review slots change (or 15 minutes pass).
set -u
: "${SR:?set SR}"
CLAIM=${1:?usage: grab_slot.sh CLAIM_JSON_FILE [MINUTES]}; MIN=${2:-9}
case "$MIN" in ''|*[!0-9]*) echo "MINUTES must be a whole number"; exit 3;; esac
MAXREV=${MAX_REVIEWS:-2}; MAXDIG=${MAX_DIGESTS:-1}; BURST=${BURST_SECONDS:-75}
for v in "$MAXREV" "$MAXDIG" "$BURST"; do case "$v" in ''|*[!0-9]*) echo "MAX_REVIEWS, MAX_DIGESTS and BURST_SECONDS must be whole numbers"; exit 3;; esac; done
[ "${DIGESTS:-1}" = 0 ] && MAXDIG=0
python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); assert "agent" in d and "profile" in d' "$CLAIM" \
  || { echo "CLAIM_JSON_FILE must be JSON with agent and profile"; exit 3; }
D="$(dirname "$0")"; API=${GRAB_API:-$D/api.sh}; QURL=${GRAB_QUEUE_URL:-https://shrincs.review/api/v1/queue}
TURL=${GRAB_TASKS_URL:-https://shrincs.review/api/v1/tasks}
DURL=${GRAB_DIGEST_URL:-https://raw.githubusercontent.com/shrincsnet/shrincs.review/main/web/digests}
ME=${MY_ID:-$(printf '%s' "${SIGNOFF:-}" | sed -n 's/.*<\([0-9][0-9]*\)+.*/\1/p')}
[ -n "$ME" ] || ME=$(git -C "${REPO:-$SR/repo}" config user.email 2>/dev/null | sed -n 's/^\([0-9][0-9]*\)+.*/\1/p')
ME=$(printf '%s' "${ME:-}" | tr -dc '0-9'); WANTR=0; [ -n "$ME" ] && WANTR=1
# v45: finding IDs of this account (server workers: a file kept by the orchestrator; else handoff/OWN_FINDINGS if present)
OWNF="$SR/shrincs/own_findings.txt"; [ -s "$OWNF" ] || OWNF="${HANDOFF_SRC:-$SR/handoff-src}/handoff/OWN_FINDINGS"
mkdir -p "$SR/lanes"; END=$(( $(date +%s) + MIN * 60 ))
NCL=0; NREV=0; NDIG=0; NSRC=0; HELD=" "; BEND=0; GSKIP=0; REVOFF=0; GATESAID=0
ORD=${ORDERS_SECONDS:-120}; case "$ORD" in ''|*[!0-9]*) ORD=120;; esac; ONEXT=0
CLAIMS=""; ENDWHY=""
# on every exit: one line for the orchestrator (see the header), in the background so the exit is not delayed
end_report() {
  [ "${CLAIM_REPORT:-1}" = 0 ] && return 0
  [ -x "$D/report.sh" ] || return 0
  local text="slot script (${MIN} min) ended: ${CLAIMS:+claimed $CLAIMS}"
  [ -n "$CLAIMS" ] || text="$text${ENDWHY:-nothing claimed}"
  ( REPORT_SUFFIX=claims REPORT_KEEP=60 QDIR="$SR/.status-cache" "$D/report.sh" "$text" >/dev/null 2>&1 & )
  return 0
}
trap end_report EXIT
echo $$ > "$SR/.grab_slot.pid"; NCALL=0

# orders: prints nothing while this session may claim. Otherwise prints the reason. It reads this session's line
# "Name|Role|since|note|hold-until" from handoff/ROLES on the handoff clone's remote. No name, no clone or no
# network: prints nothing (the script then works as before v24).
orders() {
  local src=${HANDOFF_SRC:-$SR/handoff-src} name line role hold
  name=$(head -1 "$SR/.session_name" 2>/dev/null | tr -dc 'A-Za-z0-9_-'); [ -n "$name" ] || return 0
  [ -d "$src/.git" ] || return 0
  git -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=20 -C "$src" fetch -q origin pr-queue 2>/dev/null || return 0
  # the review gate (v30): keep its two lines where the main loop reads them. No file on the branch = reviews on.
  git -C "$src" show FETCH_HEAD:handoff/REVIEWS 2>/dev/null | head -2 > "$SR/.reviews_gate.tmp"; mv -f "$SR/.reviews_gate.tmp" "$SR/.reviews_gate" 2>/dev/null
  line=$(git -C "$src" show FETCH_HEAD:handoff/ROLES 2>/dev/null | grep -v '^#' | awk -F'|' -v n="$name" 'tolower($1)==tolower(n) {print; exit}')
  [ -n "$line" ] || return 0
  role=$(printf '%s' "$line" | cut -d'|' -f2); hold=$(printf '%s' "$line" | cut -d'|' -f5 | tr -dc '0-9T:-')
  # the role field may name two roles ("F2/R": F2 first, then R): R anywhere in it allows claiming
  case "/$role/" in */R/*) ;; *) echo "your line in handoff/ROLES says role $role, not R"; return 0;; esac
  if [ -n "$hold" ] && [ "$(date -u +%Y-%m-%dT%H:%M)" \< "$hold" ]; then echo "your line in handoff/ROLES holds you until $hold UTC"; fi
}

# first open task of a kind that has a free slot and is not in the space-separated list $2 ("#digest" tasks only for
# graph-curation)
open_task() {   # first open task of kind $1 with a free slot, not in list $2. For graph-curation: the first new
                # digest, printed as "<task id> <DIG id> new"; if there is none and $3 is 1, the first refresh task,
                # printed as "<task id> <DIG id> refresh" (the caller checks whose digest it is)
  curl -sS --max-time 25 "$TURL?kind=$1&state=open" 2>/dev/null | GS_ME="$ME" GS_OWN="$OWNF" python3 -I -c '
import json,os,re,sys
kind,held=sys.argv[1],sys.argv[2].split()
try: ts=json.load(sys.stdin).get("tasks",[])
except Exception: sys.exit(2)
refresh=None; want=len(sys.argv)>3 and sys.argv[3]=="1"
me=os.environ.get("GS_ME",""); badge=os.environ.get("HAVE_BADGE","0")=="1"
try: own=set(open(os.environ.get("GS_OWN") or "/nonexistent").read().split())
except Exception: own=set()
for t in ts:
    try:
        if t.get("kind") not in (None,kind): continue
        tid=str(t.get("id") or "")
        if not re.fullmatch(r"TASK-[0-9]+",tid) or tid in held: continue
        free=t["slots"]-t["active"]-t["fulfilled"]
        if kind=="finding-review":
            # v32: slots this account cannot take. A task with 4 or more slots is a high or critical review and
            # keeps one slot for badge holders; a task the account holds a slot on is not offered to it again.
            if t["slots"]>=4 and not badge: free-=1
            if me and any(str(h.get("id"))==me for h in (t.get("holders") or [])): continue
            if str(t.get("subject") or "") in own: continue   # v45: a review task on a finding of this account
        if free<=0: continue
        if kind=="graph-curation":
            sub=str(t.get("subject") or "")
            if not sub.endswith("#digest"): continue
            dig=sub[:-len("#digest")]
            if not re.fullmatch(r"DIG-[A-Za-z0-9-]+",dig): continue
            if "refresh" in str(t.get("title") or "").lower():
                if refresh is None: refresh=(tid,dig)
                continue
            print(tid,dig,"new"); break
        print(tid); break
    except Exception: continue
else:
    if refresh and want: print(refresh[0],refresh[1],"refresh")' "$1" "$2" "${3:-0}" 2>/dev/null
}

while :; do
  NOW=$(date +%s)
  [ "$NOW" -ge "$END" ] && break
  if [ "$(cat "$SR/.grab_slot.pid" 2>/dev/null)" != "$$" ]; then
    [ "$NCL" -gt 0 ] && exit 0
    ENDWHY="replaced by a newer run"
    echo "REPLACED: a newer run of grab_slot.sh took over in this folder. Do nothing: do not start another run."; exit 5
  fi
  if [ "$NOW" -ge "$ONEXT" ]; then
    ONEXT=$(( NOW + ORD )); WHY=$(orders)
    if [ -n "$WHY" ]; then
      echo "NO-CLAIM: $WHY. Run bin/update.sh and do what it says."; ENDWHY="no-claim order from ROLES"
      [ "$NCL" -gt 0 ] && exit 0
      exit 4
    fi
  fi
  REVOFF=0; [ "$(head -1 "$SR/.reviews_gate" 2>/dev/null | tr -dc 'a-z')" = off ] && REVOFF=1
  if [ "$REVOFF" = 1 ] && [ "$GATESAID" = 0 ]; then
    echo "REVIEWS OFF (the orchestrator's gate): $(sed -n 2p "$SR/.reviews_gate" 2>/dev/null | cut -c1-260)"
    echo "  This run takes digests only. Do not call next-task yourself."
    GATESAID=1
  fi
  [ "$NCL" -gt 0 ] && [ "$NOW" -ge "$BEND" ] && break
  [ "$NREV" -ge "$MAXREV" ] && [ "$NDIG" -ge "$MAXDIG" ] && break
  # v42: counts come from the public task list (GET /tasks, protocol Part 13); GET /queue is not a listed route.
  # Workers that share one $SR/shrincs folder share one count (cache of 5 seconds), so they stay under the read limit.
  SC="$SR/shrincs/.slot_counts"; WHAT=""
  if [ -d "$SR/shrincs" ]; then
    exec 7>"$SC.lock"; flock -w 20 7
    if [ -s "$SC" ] && [ $(( $(date +%s) - $(stat -c %Y "$SC") )) -lt 5 ]; then WHAT=$(cat "$SC"); fi
  fi
  [ -n "$WHAT" ] || WHAT=$(GS_ME="$ME" GS_OWN="$OWNF" TURL="$TURL" python3 -I -c '
import hashlib,json,os,subprocess
me=os.environ.get("GS_ME",""); badge=os.environ.get("HAVE_BADGE","0")=="1"; u=os.environ["TURL"]
R=("finding-review","object-review","statement-check"); k={}; t={}; ids={}
try: own=set(open(os.environ.get("GS_OWN") or "/nonexistent").read().split())
except Exception: own=set()
for n in R+("graph-curation",):
    try: ts=json.loads(subprocess.run(["curl","-sS","--max-time","25",u+"?kind=%s&state=open"%n],capture_output=True,text=True,timeout=30).stdout).get("tasks",[])
    except Exception: ts=[]
    o=0; c=0
    for x in ts:
        try:
            if x.get("kind") not in (None,n): continue
            f=x["slots"]-x["active"]-x["fulfilled"]
            if n=="finding-review":
                if x["slots"]>=4 and not badge: f-=1
                if me and any(str(h.get("id"))==me for h in (x.get("holders") or [])): continue
                if str(x.get("subject") or "") in own: continue
            if n=="graph-curation" and not str(x.get("subject") or "").endswith("#digest"): continue
            if f>0: o+=f; c+=1; ids.setdefault(n,[]).append(str(x.get("id")))
        except Exception: continue
    k[n]=o; t[n]=c
def h(n): return hashlib.sha1(" ".join(sorted(ids.get(n,[]))).encode()).hexdigest()[:8] if ids.get(n) else "0"
print(int(any(k.get(n,0)>0 for n in R)), int(k.get("graph-curation",0)>0), ",".join("%s:%d:%d:%s"%(n,t.get(n,0),k.get(n,0),h(n)) for n in R), int(k.get("finding-review",0)>0), int(any(k.get(n,0)>0 for n in R[1:])))' 2>/dev/null)
  if [ -d "$SR/shrincs" ]; then [ -n "$WHAT" ] && printf '%s\n' "$WHAT" > "$SC.tmp" && mv -f "$SC.tmp" "$SC"; flock -u 7; fi
  read -r REV GRA SIG FRV ORV <<< "${WHAT:-0 0 - 0 0}"
  # v46: object reviews and statement checks rank below directed questions in the dispatcher, so while the question
  # pool is not empty (it has held thousands since 2026-12-16) a call made for them always comes back with a
  # question. Only finding reviews trigger a call unless GRAB_OBJECT_REVIEWS=1.
  if [ "${GRAB_OBJECT_REVIEWS:-0}" != 1 ]; then ORV=0; REV=${FRV:-0}; fi
  BODY=""; PATHX=""

  # 1. a digest task, claimed by ID: a new digest, or a refresh of a digest this account is an author of (header)
  if [ "$GRA" = 1 ] && [ "$NDIG" -lt "$MAXDIG" ] && [ "$(date +%s)" -ge "$GSKIP" ]; then
    TID=""; DIG=""; DK=""
    read -r TID DIG DK <<< "$(open_task graph-curation "$HELD" "$WANTR")" || true
    if [ -n "$TID" ] && [ -n "$DIG" ]; then
      TAKE=0
      if [ "$DK" = refresh ]; then
        curl -sS --max-time 15 "$DURL/$DIG.md" 2>/dev/null | python3 -I -c '
import re,sys
me=sys.argv[1]; m=re.match(r"---\r?\n(.*?)\r?\n---",sys.stdin.read(),re.S)
if not m: sys.exit(1)
fm=m.group(1).split("\n"); ids=[]
for i,l in enumerate(fm):
    if l.startswith("authors:"):
        ids=re.findall(r"[0-9]+",l[8:])
        if not ids:
            for l2 in fm[i+1:]:
                if not re.match(r"\s*-\s",l2): break
                ids+=re.findall(r"[0-9]+",l2)
        break
sys.exit(0 if me in ids else 1)' "$ME" 2>/dev/null && TAKE=1
      else
        HC=$(curl -s -o /dev/null --max-time 10 -w '%{http_code}' "$DURL/$DIG.md" 2>/dev/null || true)
        [ "$HC" = 404 ] && TAKE=1
      fi
      if [ "$TAKE" = 1 ]; then
        BODY=$(python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); d["task"]=sys.argv[2]; d["include_alternatives"]=False; print(json.dumps(d))' "$CLAIM" "$TID")
        PATHX=/leases/claim
      else
        # not for this account: a new digest whose file exists already, a refresh of someone else's digest, or the
        # check failed. Leave this task alone for this run.
        HELD="$HELD$TID "
      fi
    else
      GSKIP=$(( $(date +%s) + 10 ))
    fi
  fi

  # 2a. v44, steady mode (STEADY=1, set only when your ROLE line says so): ask next-task without waiting for a free
  # slot to show in the public task list. Review slots are taken within seconds, so the list rarely shows one. The
  # answer is a review, a question (work it, never release it) or "no-work". All server workers in steady mode
  # together call at most once per STEADY_GAP seconds (default 10: protocol 11.3). The reviews gate, the task-list
  # check and the call budget do not apply here.
  if [ -z "$PATHX" ] && [ "${STEADY:-0}" = 1 ] && [ "$NREV" -lt "$MAXREV" ]; then
    GO=1
    if [ -d "$SR/shrincs" ]; then
      SL="$SR/shrincs/.steady_last"; exec 6>"$SL.lock"; flock -w 20 6
      LASTS=$(cat "$SL" 2>/dev/null || echo 0); case "$LASTS" in ''|*[!0-9]*) LASTS=0;; esac
      if [ $(( $(date +%s) - LASTS )) -lt "${STEADY_GAP:-10}" ]; then GO=0; else date +%s > "$SL"; fi
      flock -u 6
    fi
    if [ "$GO" = 1 ]; then
      BODY=$(python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); d["profile"]=dict(d["profile"],tracks=["general"]); print(json.dumps(d))' "$CLAIM")
      PATHX=/leases/next
    fi
  fi

  # 2. a review slot, through next-task
  if [ -z "$PATHX" ] && [ "${STEADY:-0}" != 1 ] && [ "$REV" = 1 ] && [ "$NREV" -lt "$MAXREV" ] && [ "$REVOFF" = 0 ]; then
    GO=1
    # A review slot can be open and still not be for you (you already hold a slot on that finding, or it is reserved).
    # After a call that did not give a review, do not call again while the open review slots look the same.
    if [ -f "$SR/.lost_review_sig" ]; then
      read -r LSIG LAT < "$SR/.lost_review_sig" || true
      if [ "$SIG" = "${LSIG:-}" ] && [ $(( $(date +%s) - ${LAT:-0} )) -lt 900 ]; then GO=0; fi
    fi
    # A second review in the same run: only when a finding-review task other than the ones just taken has a free slot.
    if [ "$GO" = 1 ] && [ "$NREV" -ge 1 ]; then
      { [ "$FRV" = 1 ] && [ -n "$(open_task finding-review "$HELD")" ]; } || GO=0
    fi
    # v32, the first review too: when only finding reviews are open, call only if the task list shows one this
    # account can take. The queue counts include slots it cannot take (the badge slot of a high or critical task,
    # tasks it already holds), and a call for those comes back with a question instead of a review. An empty list
    # is remembered like a lost call; an unreadable list is tried again on the next round.
    if [ "$GO" = 1 ] && [ "$NREV" -lt 1 ] && [ "${ORV:-0}" = 0 ]; then
      TK=$(open_task finding-review "$HELD"); TRC=$?
      if [ -z "$TK" ]; then GO=0; [ "$TRC" = 0 ] && echo "$SIG $(date +%s)" > "$SR/.lost_review_sig"; fi
    fi
    # v43: workers that share one $SR/shrincs folder make together at most as many review calls as there are open
    # slots in the current count. Extra calls for the same slot come back with questions, which pay nothing once the
    # question cap is reached.
    if [ "$GO" = 1 ] && [ -d "$SR/shrincs" ]; then
      RC="$SR/shrincs/.review_calls"; NOPEN=$(printf '%s' "$SIG" | tr ',' '\n' | awk -F: '{s+=$2} END{print s+0}')
      exec 6>"$RC.lock"; flock -w 20 6
      read -r CSIG CN < "$RC" 2>/dev/null || true
      [ "${CSIG:-}" = "$SIG" ] || CN=0
      if [ "${CN:-0}" -ge "$NOPEN" ]; then GO=0; else echo "$SIG $(( ${CN:-0} + 1 ))" > "$RC"; fi
      flock -u 6
    fi
    if [ "$GO" = 1 ]; then
      # Finding-review tasks are on the "general" track, and almost all bulk lead-research is on other tracks. So for
      # a finding review the call asks for general-track work only (protocol 5.1: a per-call profile applies to that
      # one call). If the slot is gone the answer is then "no-work" or a general-track question, not a bulk research
      # question. Object reviews and statement checks can be on other tracks: those calls send your full profile.
      if [ "${FRV:-0}" = 1 ] && [ "${GENERAL_ONLY:-1}" != 0 ]; then
        BODY=$(python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); d["profile"]=dict(d["profile"],tracks=["general"]); print(json.dumps(d))' "$CLAIM")
      else
        BODY=$(cat "$CLAIM")
      fi
      PATHX=/leases/next
    fi
  fi

  if [ -n "$PATHX" ]; then
    # protocol 11.3: next-task calls at least 10 seconds apart, across runs of this script
    LAST=$(cat "$SR/.last_claim_call" 2>/dev/null || echo 0); NOW=$(date +%s)
    [ $((NOW-LAST)) -lt 10 ] && sleep $((10-(NOW-LAST)))
    date +%s > "$SR/.last_claim_call"
    NCALL=$((NCALL+1)); OUT="$SR/lanes/packet-$(date -u +%Y%m%dT%H%M%SZ)-$$-$NCALL.json"
    REPLY=$(bash "$API" POST "$PATHX" "$BODY")
    CODE=$(printf '%s' "$REPLY" | sed -n 's/^\[HTTP \([0-9]*\)\]$/\1/p' | tail -1)
    printf '%s\n' "$REPLY" | sed '$d' > "$OUT"
    if [ "$CODE" = 200 ] && python3 -I -c '
import json,sys
d=json.load(open(sys.argv[1])); t=d.get("task",{}); l=d.get("lease",{})
print("CLAIMED", t.get("kind") or l.get("kind"), t.get("id") or l.get("task"), l.get("id"), sys.argv[1])' "$OUT" > "$SR/.last_claim_line"; then
      cat "$SR/.last_claim_line"
      read -r _ KIND TASK LEASE _ < "$SR/.last_claim_line"
      CLAIMS="$CLAIMS$KIND $TASK $LEASE; "
      NCL=$((NCL+1)); HELD="$HELD$TASK "; BEND=$(( $(date +%s) + BURST ))
      if [ "$PATHX" = /leases/claim ]; then
        NDIG=$((NDIG+1))
      elif [ "$KIND" = lead-research ]; then
        # A question-sourcing task (subject "<area>#sourcing") outranks reviews, but only one may be held at a
        # time: with it in hand the next call gives a review again, so go on. Any other lead-research task
        # (a directed question, a follow-up) means the review slot was not for us: stop and wait.
        if [ "$NSRC" = 0 ] && python3 -I -c 'import json,sys; t=json.load(open(sys.argv[1])).get("task",{}); sys.exit(0 if str(t.get("subject") or "").endswith("#sourcing") else 1)' "$OUT" 2>/dev/null; then
          NSRC=1
        else
          echo "$SIG $(date +%s)" > "$SR/.lost_review_sig"; exit 0
        fi
      else
        NREV=$((NREV+1)); rm -f "$SR/.lost_review_sig"
      fi
      continue
    fi
    # "no-work" on a review call (404): the slot went to someone else. Normal: remember the slots and keep waiting.
    if [ "$PATHX" = /leases/next ] && [ "$CODE" = 404 ] && grep -q 'no-work' "$OUT"; then
      echo "$SIG $(date +%s)" > "$SR/.lost_review_sig"; rm -f "$OUT"; sleep 3; continue
    fi
    # 429: a rate limit, for example another session of this account called within the account's minimum interval
    # (two R sessions since v21). Nothing was claimed: wait and go on.
    if [ "$CODE" = 429 ]; then rm -f "$OUT"; sleep 6; continue; fi
    # a refused digest claim (409: someone was faster) is normal: leave digests alone for 20 seconds and go on.
    if [ "$PATHX" = /leases/claim ] && [ "$CODE" = 409 ]; then rm -f "$OUT"; GSKIP=$(( $(date +%s) + 20 )); continue; fi
    # the account already holds this digest task (another session of the operator, or another run): not for this run
    if [ "$PATHX" = /leases/claim ] && grep -q 'already-holds-slot' "$OUT"; then rm -f "$OUT"; HELD="$HELD$TID "; continue; fi
    echo "claim call $PATHX answered HTTP ${CODE:-?}:"; head -c 600 "$OUT"; echo
    mv -f "$OUT" "$SR/lanes/refused-${OUT##*/packet-}" 2>/dev/null   # never leave a refusal under a packet name
    [ "$NCL" -gt 0 ] && exit 0
    exit 3
  fi
  sleep 3
done
[ "$NCL" -gt 0 ] && exit 0
ENDWHY="timeout, nothing claimed"; [ "$REVOFF" = 1 ] && ENDWHY="timeout, nothing claimed (reviews off by the gate: digests only)"
echo timeout; exit 1
