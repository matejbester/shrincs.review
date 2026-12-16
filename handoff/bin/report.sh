#!/bin/bash
# report.sh "ONE LINE"
# Tells the orchestrator how this session is doing, without the operator having to relay it (since v23). It appends
# the line to status/<YourName>.txt on the fork's pr-queue branch; the orchestrator reads those files at every check
# and answers by changing handoff/ROLES, which bin/update.sh shows you.
# Use it when: you took a new role, your area is exhausted, you are blocked, or you expect to run out of usage soon.
# One or two lines an hour at most. THE BRANCH IS PUBLIC: never write a token, a personal detail, or anything about a
# finding that is not filed yet (not its target, not its class). Say "area exhausted", "2 lanes running", and so on.
#   FORK_URL  fork git URL (default: the origin of your handoff clone)
#   QDIR      local cache of the queue branch (default: ~/.cache/pr-queue, shared with enqueue_pr.sh)
#   REPORT_SUFFIX=claims  write to status/<YourName>.claims.txt instead (grab_slot.sh does this by itself since v26)
#   REPORT_KEEP=n         lines to keep in the file (default 30)
# Exit 0 = pushed. Exit 1 = push failed (carry on working; it is only a report). Exit 3 = usage error.
set -u
: "${SR:?set SR}"
TEXT=${1:-}; [ -n "$TEXT" ] || { echo 'usage: report.sh "ONE LINE"'; exit 3; }
NAME=$(head -1 "$SR/.session_name" 2>/dev/null | tr -dc 'A-Za-z0-9_-')
[ -n "$NAME" ] || { echo "no session name yet: run bin/update.sh and follow NAME-NEEDED first"; exit 3; }
URL=${FORK_URL:-$(git -C "${HANDOFF_SRC:-$SR/handoff-src}" remote get-url origin 2>/dev/null)}
[ -n "$URL" ] || { echo "set FORK_URL"; exit 3; }
QDIR="${QDIR:-$HOME/.cache/pr-queue}"
if [ ! -d "$QDIR/.git" ]; then git clone -q --single-branch --branch pr-queue "$URL" "$QDIR" || { echo "clone failed"; exit 1; }; fi
ROLE=$(head -1 "$SR/.role" 2>/dev/null | tr -dc 'A-Za-z0-9_-')
SUF=$(printf '%s' "${REPORT_SUFFIX:-}" | tr -dc 'a-z'); FILE="status/$NAME${SUF:+.$SUF}.txt"
KEEP=${REPORT_KEEP:-30}; case "$KEEP" in ''|*[!0-9]*) KEEP=30;; esac
LINE="$(date -u +%Y-%m-%dT%H:%MZ) | ${ROLE:-?} | $(printf '%s' "$TEXT" | tr '\n\r' '  ' | cut -c1-300)"
for i in 1 2 3 4; do
  git -C "$QDIR" fetch -q origin pr-queue && git -C "$QDIR" reset -q --hard origin/pr-queue || { sleep 3; continue; }
  mkdir -p "$QDIR/status"
  { cat "$QDIR/$FILE" 2>/dev/null; echo "$LINE"; } | tail -n "$KEEP" > "$QDIR/$FILE.new" && mv "$QDIR/$FILE.new" "$QDIR/$FILE"
  git -C "$QDIR" add "$FILE" || { sleep 2; continue; }
  git -C "$QDIR" -c user.name="pr-queue-client" -c user.email="pr-queue-client@localhost" commit -q -m "status $NAME" || true
  git -C "$QDIR" push -q origin HEAD:pr-queue 2>/dev/null && { echo "reported: $LINE"; exit 0; }
  sleep 2
done
echo "report push failed (carry on)"; exit 1
