#!/usr/bin/env bash
# pr_queue_runner.sh: opens PRs on the upstream shrincs.review repo for branches queued on your fork.
#
# Agents push a one-commit branch (t/TASK-nnnnnn/<lease>, r/REV-nnnnnn, or for a finding
# t/<TASK-nnnnnn|unsolicited-finding>/<lease>/FND-nnnnnn) to the fork and add
# queue/<id>.json to the fork's `pr-queue` branch. This script, run from cron, checks each new entry
# and runs `gh pr create`, then writes results/<id>.json back to `pr-queue`.
#
# It never checks out or executes branch content: it only fetches refs, lists changed file names,
# reads commit messages and the queued PR text (protocol F2).
#
# Config (environment):
#   FORK_OWNER     GitHub login that owns the fork (required)
#   FORK_REPO      owner/name of the fork            (default: $FORK_OWNER/shrincs.review-fork)
#   UPSTREAM_REPO  target repo                        (default: shrincsnet/shrincs.review)
#   WORKDIR        state dir                          (default: $HOME/pr-queue-work)
#   DRY_RUN        1 = check and log only: opens no PR and pushes no result (it still fills the local cache in WORKDIR) (default: 1)
#   MAX_PER_RUN    max PRs opened per run             (default: 10)
#   ALLOWED_PATHS_RE  optional extra regex every changed file must match. The standing rule is per branch form
#                     (pr_queue_lib.py paths): null results, reviews, digests and findings each touch only their own paths.
#   MAX_FINDINGS_PER_DAY  finding PRs opened per UTC day; further ones are held   (default: 20)
#   MAX_AUTO_SEVERITY     highest claimed severity opened without "approved_by": "operator" (default: medium)
set -euo pipefail

: "${FORK_OWNER:?set FORK_OWNER}"
FORK_REPO="${FORK_REPO:-$FORK_OWNER/shrincs.review-fork}"
UPSTREAM_REPO="${UPSTREAM_REPO:-shrincsnet/shrincs.review}"
WORKDIR="${WORKDIR:-$HOME/pr-queue-work}"
DRY_RUN="${DRY_RUN:-1}"
MAX_PER_RUN="${MAX_PER_RUN:-10}"
ALLOWED_PATHS_RE="${ALLOWED_PATHS_RE:-}"
MAX_FINDINGS_PER_DAY="${MAX_FINDINGS_PER_DAY:-20}"
export MAX_AUTO_SEVERITY="${MAX_AUTO_SEVERITY:-medium}"
QUEUE_BRANCH=pr-queue
FORK_URL="${FORK_URL:-https://github.com/$FORK_REPO.git}"
UPSTREAM_URL="${UPSTREAM_URL:-https://github.com/$UPSTREAM_REPO.git}"
LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/pr_queue_lib.py"

mkdir -p "$WORKDIR"
exec 9>"$WORKDIR/.lock"
flock -n 9 || { echo "another run is active"; exit 0; }

log() { echo "$(date -u +%FT%TZ) $*"; }

# Bare mirror for refs (never checked out) and a small clone of the queue branch.
REPO="$WORKDIR/refs.git"; QUEUE="$WORKDIR/queue"
if [ ! -d "$REPO" ]; then
  git init -q --bare "$REPO"
  git -C "$REPO" remote add fork "$FORK_URL"
  git -C "$REPO" remote add upstream "$UPSTREAM_URL"
fi
git -C "$REPO" fetch -q upstream "+refs/heads/main:refs/up/main"
if [ ! -d "$QUEUE/.git" ]; then
  git clone -q --single-branch --branch "$QUEUE_BRANCH" "$FORK_URL" "$QUEUE"
fi
git -C "$QUEUE" fetch -q origin "$QUEUE_BRANCH"
git -C "$QUEUE" reset -q --hard "origin/$QUEUE_BRANCH"
mkdir -p "$QUEUE/results"

opened=0; wrote=0
fnd_today="$(python3 -I "$LIB" count "$QUEUE/results")"
# Scratch files go under WORKDIR, not /tmp: on 2026-12-16 the server's /tmp filled up, and a body file that cannot
# be written would have marked a good entry as rejected.
TMP="$(mktemp -d -p "$WORKDIR" runtmp.XXXXXX)"; trap 'rm -rf "$TMP"' EXIT

record() { # id branch status pr url message
  if [ "$DRY_RUN" = 1 ]; then log "DRY $1: $3 ${4:+PR $4 }$6"; return; fi
  python3 -I "$LIB" result "$QUEUE/results/$1.json" "$@"; wrote=$((wrote+1)); log "$1: $3 ${4:+PR $4 }$6"
}

shopt -s nullglob
for entry in "$QUEUE"/queue/*.json; do
  id="$(basename "$entry" .json)"
  [ -e "$QUEUE/results/$id.json" ] && continue
  [ "$opened" -ge "$MAX_PER_RUN" ] && { log "MAX_PER_RUN reached"; break; }

  if ! meta="$(BODY_OUT="$TMP/body.md" python3 -I "$LIB" parse "$entry" "$id" 2>&1)"; then
    record "$id" "" rejected "" "" "$meta"; continue
  fi
  IFS=$'\t' read -r branch title replace_closed kind hold <<<"$meta"
  if ! lint="$(python3 -I "$LIB" lint "$TMP/body.md" 2>&1)"; then
    record "$id" "$branch" rejected "" "" "$lint"; continue
  fi

  ref="refs/q/$branch"
  if ! git -C "$REPO" fetch -q fork "+refs/heads/$branch:$ref" 2>/dev/null; then
    log "$id: branch $branch not on fork yet, will retry"; continue
  fi
  n="$(git -C "$REPO" rev-list --count "refs/up/main..$ref")"
  if [ "$n" != 1 ]; then
    record "$id" "$branch" rejected "" "" "branch must have exactly one commit on top of upstream main (has $n)"; continue
  fi
  files="$(git -C "$REPO" diff --name-only "refs/up/main...$ref")"
  if ! perr="$(printf '%s\n' "$files" | python3 -I "$LIB" paths "$branch" "$title" 2>&1)"; then
    record "$id" "$branch" rejected "" "" "$perr"; continue
  fi
  if [ -n "$ALLOWED_PATHS_RE" ]; then
    bad="$(printf '%s\n' "$files" | grep -Ev "$ALLOWED_PATHS_RE" || true)"
    if [ -n "$bad" ]; then record "$id" "$branch" rejected "" "" "changed paths not allowed: $bad"; continue; fi
  fi
  msg="$(git -C "$REPO" log -1 --format=%B "$ref")"
  for t in "Agent:" "Task:" "Signed-off-by:"; do
    if ! grep -q "^$t" <<<"$msg"; then record "$id" "$branch" rejected "" "" "commit lacks $t trailer"; continue 2; fi
  done

  gh pr list --repo "$UPSTREAM_REPO" --head "$branch" --state all --limit 20 \
     --json number,state,headRepositoryOwner,headRepository > "$TMP/prs.json"
  existing="$(python3 -I "$LIB" pick "$TMP/prs.json" "$FORK_OWNER" "${FORK_REPO#*/}" | head -1)"
  if [ -n "$existing" ]; then
    read -r num state <<<"$existing"
    if [ "$state" = OPEN ] || [ "$state" = MERGED ] || [ "$replace_closed" != 1 ]; then
      record "$id" "$branch" exists "$num" "https://github.com/$UPSTREAM_REPO/pull/$num" "already has PR ($state)"; continue
    fi
  fi

  if [ "$kind" = finding ]; then
    if [ -n "$hold" ]; then record "$id" "$branch" held "" "" "$hold"; continue; fi
    if [ "$fnd_today" -ge "$MAX_FINDINGS_PER_DAY" ]; then
      record "$id" "$branch" held "" "" "daily finding limit reached ($MAX_FINDINGS_PER_DAY); queue again after 00:00 UTC"; continue
    fi
    fnd_today=$((fnd_today+1))
  fi

  if [ "$DRY_RUN" = 1 ]; then log "DRY $id: would open PR for $branch: $title"; continue; fi
  # REST call with head_repo, so the PR comes from FORK_REPO even if the owner has several forks.
  if url="$(gh api -X POST "repos/$UPSTREAM_REPO/pulls" -f base=main -f head="$FORK_OWNER:$branch" \
             -f head_repo="${FORK_REPO#*/}" -f title="$title" -F body=@"$TMP/body.md" --jq .html_url 2>&1)"; then
    num="${url##*/}"; record "$id" "$branch" opened "$num" "$url" "opened"; opened=$((opened+1))
  else
    log "$id: gh pr create failed, will retry: $(tail -1 <<<"$url")"
  fi
done

# Renames: retitle/<id>.json {"branch","title"} renames this fork's open PR for that branch (e.g. to fix a
# shrincs-gate "naming" failure). Only the title changes; nothing else about the PR is touched.
for entry in "$QUEUE"/retitle/*.json; do
  id="$(basename "$entry" .json)"; rid="retitle__$id"
  [ -e "$QUEUE/results/$rid.json" ] && continue
  if ! meta="$(python3 -I "$LIB" retitle "$entry" "$id" 2>&1)"; then
    record "$rid" "" rejected "" "" "$meta"; continue
  fi
  IFS=$'\t' read -r branch title <<<"$meta"
  gh pr list --repo "$UPSTREAM_REPO" --head "$branch" --state open --limit 20 \
     --json number,state,headRepositoryOwner,headRepository > "$TMP/prs.json"
  num="$(python3 -I "$LIB" pick "$TMP/prs.json" "$FORK_OWNER" "${FORK_REPO#*/}" | head -1 | cut -d' ' -f1)"
  if [ -z "$num" ]; then record "$rid" "$branch" rejected "" "" "no open PR from $FORK_REPO for $branch"; continue; fi
  if [ "$DRY_RUN" = 1 ]; then log "DRY $rid: would rename PR $num to: $title"; continue; fi
  if out="$(gh api -X PATCH "repos/$UPSTREAM_REPO/pulls/$num" -f title="$title" --jq .html_url 2>&1)"; then
    record "$rid" "$branch" retitled "$num" "$out" "renamed"
  else
    log "$rid: rename failed, will retry: $(tail -1 <<<"$out")"
  fi
done

if [ "$wrote" -gt 0 ]; then
  git -C "$QUEUE" add results
  git -C "$QUEUE" -c user.name="pr-queue-runner" -c user.email="pr-queue-runner@localhost" \
      commit -q -m "pr-queue: $wrote result(s)"
  for i in 1 2 3; do
    git -C "$QUEUE" push -q origin "HEAD:$QUEUE_BRANCH" && break
    git -C "$QUEUE" pull -q --rebase origin "$QUEUE_BRANCH"
  done
fi
log "done: opened=$opened results=$wrote dry_run=$DRY_RUN"
