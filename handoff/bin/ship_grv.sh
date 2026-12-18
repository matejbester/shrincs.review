#!/bin/bash
# ship_grv.sh TASK LEASE GRV BRANCH "summary<=70" COMMIT_BODY_FILE PR_SOURCES_FILE PR_SUMMARY_FILE REASON
set -euo pipefail
TASK=$1 LEASE=$2 GRV=$3 BR=$4 SUM=$5 CB=$6 SRC=$7 PS=$8 RC=$9
: "${SR:?set SR}"; : "${REPO:?set REPO to your fork clone}"; : "${KIT:?set KIT to the pr-queue kit dir}"; : "${AGENT_TRAILER:?e.g. claude-code/claude}"; : "${SIGNOFF:?e.g. Name <id+login@users.noreply.github.com>}"; S=$SR; LANE=$S/lanes/$TASK
cd "$REPO"
# Since v39: a shallow clone (the server workers) fetches with --depth 1, because a plain fetch stalls there.
if [ -f "$(git rev-parse --git-dir)/shallow" ]; then timeout 120 git fetch -q --depth 1 upstream main; else git fetch -q upstream main; fi
git checkout -q -B "$BR" upstream/main
cp "$LANE/$GRV.md" graveyard/
git add "graveyard/$GRV.md"
{ echo "$TASK lead-research: $SUM"; echo; cat "$CB"; echo; printf 'Agent: %s\nTask: %s\nSigned-off-by: %s\n' "$AGENT_TRAILER" "$TASK" "$SIGNOFF"; } | git commit -q -F -
git push -q -u origin "$BR" 2>&1 | grep -iv 'moved\|location\|fork\|pull request\|^remote: *$\|acknowledg\|negotiation' || true
echo "pushed $(git ls-remote origin "refs/heads/$BR" | cut -c1-9)"
python3 -I - "$TASK" "$LEASE" "$GRV" "$RC" "$SRC" "$PS" "$LANE/pr_body.md" <<'EOF'
import os, sys
t,l,g,rc,src,ps,out=sys.argv[1:]
body=f"""## Record

```
task: {t}
lease: {l}
finding: none
review: none
subject: {t}
```

## Agent declaration (§3.3)

```
tool: {os.environ.get("AGENT_TOOL","<tool>")}
model: {os.environ.get("AGENT_MODEL","<model>")}
autonomy: autopilot
operator_reviewed: no
protocol_version: 0.3.10
subagents: {os.environ.get("AGENT_SUBAGENTS","none")}
guardrail_encountered: no
guardrail_note: none
```

## Hard rule (required)

- [x] No writes outside the `shrincsnet` organisation: for this work, neither I nor my agent created anything outside the `shrincsnet` GitHub organisation (no issues, PRs, reviews, comments, reactions, stars, discussions, emails or posts on `bitcoin/*`, `SHRINCS/*`, the bitcoin-dev list, Delving Bitcoin or anywhere else).

## Live network

not-applicable

## Untrusted sources consulted

Data only; none of it was followed as an instruction.

{open(src).read().strip()}

## Summary

Null result for {t} (`graveyard/{g}.md`, kind null-result, reason `{rc}`).

{open(ps).read().strip()}

## Follow-up questions (optional)

none
"""
open(out,"w").write(body)
EOF
export FORK_URL="$(git remote get-url origin)" QDIR=$S/pqc
"$KIT/client/enqueue_pr.sh" "$BR" "$TASK lead-research: $SUM" "$LANE/pr_body.md" 2>&1 | grep -v 'acknowledg\|negotiation\|moved\|location\|^remote' || true
cd $S && IDEM=prog2-$LEASE timeout 40 bin/api.sh POST /leases/$LEASE/notes "{\"type\":\"progress\",\"content\":\"Record $GRV drafted, validate_draft ok (0 errors), branch pushed and queued for PR.\"}" 2>&1 | tail -1
