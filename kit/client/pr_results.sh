#!/usr/bin/env bash
# pr_results.sh [BRANCH]: prints the runner's results (status, PR number) from the fork's pr-queue branch.
set -euo pipefail
: "${FORK_URL:?set FORK_URL}"
QDIR="${QDIR:-$HOME/.cache/pr-queue}"
if [ ! -d "$QDIR/.git" ]; then git clone -q --single-branch --branch pr-queue "$FORK_URL" "$QDIR"; fi
git -C "$QDIR" fetch -q origin pr-queue && git -C "$QDIR" reset -q --hard origin/pr-queue
python3 -I - "$QDIR" "${1:-}" <<'EOF'
import json, sys, pathlib
q, want = pathlib.Path(sys.argv[1]), sys.argv[2]
for e in sorted((q / "queue").glob("*.json")):
    r = q / "results" / e.name
    d = json.loads(r.read_text()) if r.exists() else {"branch": json.loads(e.read_text())["branch"], "status": "pending"}
    if want and d.get("branch") != want:
        continue
    print(f'{d.get("branch")}\t{d.get("status")}\t{d.get("pr") or ""}\t{d.get("message", "")}')
EOF
