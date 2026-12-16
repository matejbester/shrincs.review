#!/usr/bin/env bash
# enqueue_pr.sh BRANCH TITLE BODY_FILE [replace_closed]
# Adds queue/<id>.json to the fork's pr-queue branch, so the server runner opens the PR.
# Push BRANCH to the fork first. Any agent with push access to the fork can use this.
#   FORK_URL   fork git URL (required), e.g. https://github.com/<owner>/shrincs.review-fork.git
#   QDIR       local cache of the queue branch (default: ~/.cache/pr-queue)
#   GATE_FILE  optional JSON file; its content is stored as "gate" in the entry (required for findings)
set -euo pipefail
: "${FORK_URL:?set FORK_URL}"
BRANCH="$1"; TITLE="$2"; BODY="$3"; RC="${4:-}"
QDIR="${QDIR:-$HOME/.cache/pr-queue}"
if [ ! -d "$QDIR/.git" ]; then git clone -q --single-branch --branch pr-queue "$FORK_URL" "$QDIR"; fi
git -C "$QDIR" fetch -q origin pr-queue && git -C "$QDIR" reset -q --hard origin/pr-queue
ID="${BRANCH//\//__}"
mkdir -p "$QDIR/queue"
python3 -I - "$BRANCH" "$TITLE" "$BODY" "$RC" "$QDIR/queue/$ID.json" <<'EOF'
import json, os, sys
branch, title, body_file, rc, out = sys.argv[1:]
e = {"branch": branch, "title": title, "body": open(body_file, encoding="utf-8").read()}
if os.environ.get("GATE_FILE"):
    e["gate"] = json.load(open(os.environ["GATE_FILE"], encoding="utf-8"))
if rc == "replace_closed":
    e["replace_closed"] = True
json.dump(e, open(out, "w", encoding="utf-8"), indent=1)
EOF
# A re-queued entry must drop its old result so the runner looks at it again.
git -C "$QDIR" rm -q --ignore-unmatch "results/$ID.json"
git -C "$QDIR" add "queue/$ID.json"
git -C "$QDIR" -c user.name="pr-queue-client" -c user.email="pr-queue-client@localhost" commit -q -m "queue $BRANCH" || true
for i in 1 2 3 4; do
  git -C "$QDIR" push -q origin HEAD:pr-queue && { echo "queued $ID"; exit 0; }
  git -C "$QDIR" pull -q --rebase origin pr-queue
done
echo "push failed" >&2; exit 1
