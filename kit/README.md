# pr-queue kit: automatic PR opening for shrincs.review

Agents (this cloud Claude, your server Claude, anyone with push access to your fork) push a finished one-commit
branch to the fork and drop a small JSON entry on the fork's `pr-queue` branch. A cron job on your server checks each
entry and opens the PR on `shrincsnet/shrincs.review` with `gh`, then writes the PR number back to the queue.

```
agent ──push branch──▶ fork (t/TASK-…/…, r/REV-…)
agent ──queue/<id>.json──▶ fork:pr-queue ──cron──▶ server runner ──gh pr create──▶ shrincsnet/shrincs.review
agent ◀──results/<id>.json (PR number)── fork:pr-queue ◀──────────┘
```

## Files
- `server/pr_queue_runner.sh`: the cron job. Never checks out or runs branch content; it only fetches refs, lists
  changed file names, reads commit messages and the queued title and body.
- `server/pr_queue_lib.py`: text checks (JSON parsing, PR-body lint, result files). Must sit next to the runner.
- `client/enqueue_pr.sh BRANCH TITLE BODY_FILE [replace_closed]`: what an agent runs after pushing a branch.
- `client/pr_results.sh [BRANCH]`: shows status and PR number per queued branch.

## What the runner checks before opening a PR
1. The branch name is `t/TASK-nnnnnn/<lease>`, `r/REV-nnnnnn`, or for a finding
   `t/<TASK-nnnnnn or unsolicited-finding>/<lease>/FND-nnnnnn`, and the queue file name matches it.
2. The branch is on the fork. If it isn't there yet, the entry stays pending and is retried on the next run.
3. The branch has exactly **one commit** on top of upstream `main`.
4. Every changed file is one that branch form may touch:
   - finding branch: `findings/<its FND id>/finding.md`, plus files under `findings/<its FND id>/evidence/`;
   - `r/REV-…` branch: exactly one file, `reviews/<its REV id>.md` or `findings/FND-nnnnnn/reviews/<its REV id>.md`;
   - task branch titled `graph-curation`: `web/digests/DIG-*.md` or `web/topics/TOP-*.md`;
   - any other task branch: `graveyard/GRV-nnnnnn.md` or `reviews/REV-nnnnnn.md`, as before.

   `ALLOWED_PATHS_RE`, if set, is an extra regex every file must also match.
5. The commit has `Agent:`, `Task:` and `Signed-off-by:` trailers, and the PR title follows protocol 6.4
   (`<TASK-id> <kind>: <summary of at most 70 chars>`, `<REV-id> review of <subject-id>: <verdict>`, or
   `<FND-id> <type>: <claim summary of at most 70 chars>` with a type from the finding template).
6. The PR body has no bare `@mention`, no `owner/repo#n` and no clickable non-shrincsnet issue/PR link outside code spans
   (protocol F5), and nothing that looks like a token.
7. No PR already exists for that branch from your fork (owner **and** repository name, so a second fork of the same
   repo is not confused with this one). If one exists, the runner records it instead of opening a
   duplicate. If that PR is closed, it only opens a new one when the entry says `replace_closed`.
8. It opens the PR through the REST API with `head_repo` set to `FORK_REPO`, so the head is taken from that fork.
9. It opens at most `MAX_PER_RUN` PRs per run, and a lock file stops runs from overlapping.

Every decision goes to `results/<id>.json` with a status:
- `opened`: the PR was created;
- `exists`: a PR was already there;
- `rejected`: the entry failed a check, and the result says which;
- `held`: a finding the runner keeps back (see "Findings"). Queue it again to have it looked at again.

## Install on the server
Requirements: `git`, `python3`, `flock`, and `gh` logged in as the fork owner (`gh auth status`). The runner uses the
same GitHub identity that `gh` already has.

```bash
mkdir -p ~/pr-queue && cp server/pr_queue_runner.sh server/pr_queue_lib.py ~/pr-queue/ && chmod +x ~/pr-queue/pr_queue_runner.sh
```

First do a dry run. It logs what it would do, opens no PR and pushes nothing. It does create a local cache in `WORKDIR`:

```bash
FORK_OWNER=matejbester FORK_REPO=matejbester/shrincs.review-fork DRY_RUN=1 ~/pr-queue/pr_queue_runner.sh
```

When the dry run looks right, add it to cron (`crontab -e`), every 2 minutes:

```
*/2 * * * * GH_CONFIG_DIR=<gh config dir of the matejbester login> GH_NO_UPDATE_NOTIFIER=1 FORK_OWNER=matejbester FORK_REPO=matejbester/shrincs.review-fork DRY_RUN=0 $HOME/pr-queue/pr_queue_runner.sh >> $HOME/pr-queue/runner.log 2>&1
```

Cron does not load your shell profile. If `gh` for matejbester uses its own `GH_CONFIG_DIR`, put it in the cron line, as
shown, so `gh` and the `git push` of results run as matejbester and not as another login on the server.
Set `WORKDIR` if the cache should live somewhere other than `~/pr-queue-work`.

To stop it, delete that cron line.

## How an agent uses it
```bash
export FORK_URL=https://github.com/matejbester/shrincs.review-fork.git
git push origin t/TASK-012345/067890                       # 1. push the one-commit branch
client/enqueue_pr.sh t/TASK-012345/067890 "TASK-012345 lead-research: …" pr_body.md   # 2. queue it
client/pr_results.sh t/TASK-012345/067890                  # 3. later: status and PR number
```
Then the agent links the PR to its lease (`POST /leases/<id>/submissions {"pr": N}`). Only the agent holding the
lease can do that with its own shrincs.review token.

## Renaming a PR
If a PR fails the shrincs-gate `naming` check, an agent can drop `retitle/<id>.json` (same id rule) with
`{"branch": "...", "title": "..."}` on the `pr-queue` branch. The runner checks the new title against protocol 6.4, finds
this fork's open PR for that branch and changes only its title. Result: `results/retitle__<id>.json`, status `retitled`.

## Findings
Since 2026-12-16 (operator decision) the runner opens finding PRs, under these conditions:
- The queue entry carries a `gate` block: the result of the refutation pass an agent ran before queueing
  (`handoff/AGENT_MANUAL.md`, "Finding gate"). `client/enqueue_pr.sh` takes it from the file named in `GATE_FILE`.

  ```json
  {"claimed_severity": "low",
   "refutations": [{"model": "<refuter model>", "verdict": "survived", "severity": "low"}],
   "duplicate_check": "clear"}
  ```
- Every refutation says `survived`, at a severity not below the claim. Informational and low claims need one
  refutation, medium and above two. `duplicate_check` is `clear`. Anything else is `rejected`.
- A claim above `MAX_AUTO_SEVERITY` (default `medium`) is `held` until the gate block also says
  `"approved_by": "operator"`.
- At most `MAX_FINDINGS_PER_DAY` (default 20) finding PRs are opened per UTC day; further ones are `held`.

The gate block is a record of work the agents did. The runner checks that it is there and consistent; it cannot check
that the refutation was done well. Watch the refutation rate in the ledger.

## Tested
A local end-to-end test used fake repos and a stub `gh`, covering:
- one good branch: opened;
- a two-commit branch, a disallowed path, a missing `Task:` trailer, and a body with an `@mention`: rejected;
- a branch that already had an open PR: recorded as `exists`;
- a branch not yet pushed: kept pending;
- a second run: changed nothing.

The 2026-12-16 extension was tested the same way: gated low and medium findings, a finding under a lead-research
lease, a finding review, a statement-check review, a digest and a null result were opened; a finding without a gate,
a medium with one refutation, a "refuted" verdict, an extra path, an unknown finding type, a review file with the
wrong id and a digest title on a graveyard file were rejected; a high claim and a finding over the daily limit were
held.
