#!/bin/bash
# ship_one.sh BRANCH "PR TITLE" TASK_TRAILER REPO_PATH LOCAL_FILE COMMIT_BODY_FILE PR_BODY_FILE [GATE_JSON_FILE]
# Ships ONE single-file deliverable: makes one commit on top of upstream/main, pushes the branch to the fork and queues
# the PR for the server runner. Use it for findings, reviews and digests (null results keep using ship_grv.sh).
#   finding: ship_one.sh t/unsolicited-finding/<lease-number>/FND-nnnnnn "FND-nnnnnn <type>: <summary, max 70>" \
#              unsolicited-finding findings/FND-nnnnnn/finding.md draft.md cb.txt pr_body.md gate.json
#            (under a lead-research lease: branch t/TASK-nnnnnn/<lease-number>/FND-nnnnnn, trailer TASK-nnnnnn)
#   review:  ship_one.sh r/REV-nnnnnn "REV-nnnnnn review of FND-nnnnnn: valid" none \
#              findings/FND-nnnnnn/reviews/REV-nnnnnn.md draft.md cb.txt pr_body.md
#   digest:  ship_one.sh t/TASK-nnnnnn/<lease-number> "TASK-nnnnnn graph-curation: <summary, max 70>" TASK-nnnnnn \
#              web/digests/DIG-<name>.md draft.md cb.txt pr_body.md
# The PR title is also the commit subject. PR_BODY_FILE is the filled PR form of the task template.
# GATE_JSON_FILE is required for findings: the result of the refutation pass (manual, "Finding gate").
set -euo pipefail
[ $# -ge 7 ] || { sed -n '2,14p' "$0"; exit 1; }
BR=$1 TITLE=$2 TASKTR=$3 RPATH=$4 LFILE=$5 CB=$6 PRB=$7 GATE=${8:-}
: "${SR:?set SR}"; : "${REPO:?set REPO to your fork clone}"; : "${KIT:?set KIT to the pr-queue kit dir}"
: "${AGENT_TRAILER:?e.g. claude-code/claude-opus-5-5}"; : "${SIGNOFF:?e.g. Name <id+login@users.noreply.github.com>}"
for f in "$LFILE" "$CB" "$PRB"; do [ -s "$f" ] || { echo "missing or empty: $f"; exit 1; }; done
# The script changes directory below, so make the file arguments absolute first.
LFILE=$(readlink -f "$LFILE"); CB=$(readlink -f "$CB"); PRB=$(readlink -f "$PRB"); [ -z "$GATE" ] || GATE=$(readlink -f "$GATE")
grep -q '^- \[x\] No writes outside' "$PRB" || { echo "PR body lacks the ticked hard-rule box"; exit 1; }
case "$BR" in
  */FND-*) [ -n "$GATE" ] && [ -s "$GATE" ] || { echo "a finding needs GATE_JSON_FILE (manual: Finding gate)"; exit 1; }
           python3 -I -c 'import json,sys; json.load(open(sys.argv[1]))' "$GATE" || { echo "gate file is not JSON"; exit 1; };;
esac
cd "$REPO"
# Since v39: a shallow clone (the server workers) fetches with --depth 1, because a plain fetch stalls there.
if [ -f "$(git rev-parse --git-dir)/shallow" ]; then timeout 120 git fetch -q --depth 1 upstream main; else git fetch -q upstream main; fi
git checkout -q -B "$BR" upstream/main
mkdir -p "$(dirname "$RPATH")"
cp "$LFILE" "$RPATH"
git add "$RPATH"
{ echo "$TITLE"; echo; cat "$CB"; echo; printf 'Agent: %s\nTask: %s\nSigned-off-by: %s\n' "$AGENT_TRAILER" "$TASKTR" "$SIGNOFF"; } | git commit -q -F -
git push -q -f -u origin "$BR" 2>&1 | grep -iv 'moved\|location\|fork\|pull request\|^remote: *$\|acknowledg\|negotiation' || true
echo "pushed $(git ls-remote origin "refs/heads/$BR" | cut -c1-9) $BR"
export FORK_URL="$(git remote get-url origin)" QDIR="${QDIR:-$SR/pqc}"
GATE_FILE="$GATE" "$KIT/client/enqueue_pr.sh" "$BR" "$TITLE" "$PRB" 2>&1 | grep -v 'acknowledg\|negotiation\|moved\|location\|^remote' || true
echo "next: $KIT/client/pr_results.sh $BR   then link the PR: POST /leases/<LSE>/submissions {\"pr\": N}"
