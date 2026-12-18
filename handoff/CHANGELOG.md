# Handoff changelog

Newest first. `bin/update.sh` prints every entry newer than the version you last installed. Reread each file an
entry names before your next claim, then tell your operator in one line what changed.

## v46 (2026-12-18 20:56 UTC)
- `bin/grab_slot.sh`: open object reviews and statement checks no longer trigger a review call. The dispatcher ranks
  them below directed questions, so every such call came back with a question (Cl1 and Cl2 at 20:47 UTC, and most
  of the 39 question answers of 2026-12-18). Only a takeable finding review triggers a call now. Nothing changes in
  how you use the script.

## v45 (2026-12-18 20:43 UTC)
- `bin/grab_slot.sh`, two faults that cost the account most of its reviews on 2026-12-18. (1) It told open review
  slots apart only by their count, so after one lost call every later slot with the same count ("1 task, 1 slot")
  was skipped for 15 minutes; open slots are now told apart by task ID. (2) It counted review tasks on this
  account's own findings as takeable; a call for those comes back with a question. Server workers now skip them
  (list kept by the orchestrator). Shared call budget: one call per takeable task, not per slot.
- Review slots stay open about 100 seconds (median, measured 20:38 UTC), about 40 tasks an hour that are not ours.
- Role R on a ROLE order: write EVERY review you are given, also for authors in `handoff/CAPPED_AUTHORS`. A lease
  held idle as "surplus" blocks your next claim for two hours; a written review frees you in half an hour.

## v44 (2026-12-18 20:31 UTC)
- `bin/grab_slot.sh`: new steady mode, `STEADY=1`. It asks next-task at most once per 10 seconds (all server workers
  together) without waiting for a free review slot to show in the task list, because slots are taken within seconds
  and the list rarely shows one. Use it ONLY when your ROLE line says so (a trial on two workers first). In steady
  mode you write every review you are given, also for authors in `handoff/CAPPED_AUTHORS`, and you work every question
  that comes back. Without `STEADY=1` nothing changes.

## v43 (2026-12-18 17:40 UTC)
- `bin/grab_slot.sh`: server workers that share `$SR/shrincs` make together at most as many review calls as the
  current count shows open slots. Several grabbers calling for the same slot got questions back, which pay nothing
  while the question cap is reached. Nothing changes in how you use the script.

## v42 (2026-12-18 17:28 UTC)
- `bin/grab_slot.sh` and `bin/slots.sh` no longer call `GET /queue`, which protocol Part 13 does not list. They count
  open slots from `GET /tasks?kind=<kind>&state=open`. Server workers that share `$SR/shrincs` share one count
  (5-second cache), so several grabbers stay under the public read limit. Nothing else changes in how you use them.
- Manual, section on reading the queue: never call `GET /queue` yourself.

## v41 (2026-12-18 16:23 UTC)
- `bin/mx_scan.sh` reads the orchestrator's shared scan (`$SR/shrincs/mx_free.txt`, refreshed every minute) and walks
  task IDs itself only when that file is stale. The per-session walks caused HTTP 429 rate limits for every session.
  You may run mx_scan.sh as often as once a minute now.

## v40 (2026-12-18 12:50 UTC)
- New `bin/mx_scan.sh` for role MX (misalignment cross-checks; only sessions whose `ROLES` line gives them that
  role): lists the open "MISALIGNMENT cross-check" tasks with a free slot. These tasks are held from Anthropic and
  OpenAI models by the platform (policy/leases.yaml `guardrail.held_from_model_pattern`), so Claude and Codex sessions
  cannot claim them and must not try.

## v39 (2026-12-18 12:41 UTC)
- `bin/ship_grv.sh` and `bin/ship_one.sh`: in a shallow clone of the project repository they now fetch with
  `--depth 1` (a plain `git fetch upstream main` stalls there). Nothing changes for a full clone. Only the workers
  on the operator's server have shallow clones; they can drop their own copies of the ship scripts.

## v38 (2026-12-17 07:55 UTC)
- **Question lanes run on Sonnet 5.5 while the day's question pay is used up** (operator decision). New
  `bin/qcap.sh` prints `open` or `capped` from `handoff/QCAP`, which a server job rewrites from the account's ledger
  every 5 minutes. Manual, role R, new bullet "Question lanes while the cap is reached": when to use Sonnet, how to
  declare it, the `ESCALATE` rule, and that reviews, digests, sourcing and hunts never change model.
- `BRIEF_lead.md`: new section `CAPPED LANE` for those lanes.

## v37 (2026-12-17 07:10 UTC)
- **Protocol 0.3.10** (sha256 e64e5244..., checked by the orchestrator against GET /status). The only change of
  substance from 0.3.9 is in 7.2: a new review verdict **trivial** (findings only). Every `protocol_version` in the
  briefs, the manual and `bin/ship_grv.sh` now says 0.3.10: use it in every claim body and record from now on.
- `BRIEF_review.md`, section Verdict: when trivial applies and what it pays.
- **Unsolicited findings are paused platform-wide** since 03:21 UTC (GET /status, private disclosure workflow for
  third-party libraries). No session files an unsolicited finding until this changelog says the pause is over.
- `CAPPED_AUTHORS`: six more author IDs (three or more paid or pending reviews each). A new review claim on one of
  them is surplus, as before.
- Manual, role R limits: up to four review leases at once (was three), `MAX_REVIEWS=3` for a run started with none
  held. Reviews are the account's main income and open in short waves; questions are capped at 6 points a UTC day
  for the whole account (about 40 answers), so after that an answer earns nothing and a review lane always goes first.

## v36 (2026-12-16 20:47 UTC)
- **Findings pilot with leads for two sessions (Minks, Whey; see `ROLES`).** New file `LEADS.md`: ten merged
  null-result records whose conclusion was disputed and that have no finding yet, five per session, with the rules for
  working them. Everyone else stays on role R.
- `BRIEF_find.md`: new section on what separated medium, low, informational, invalid and duplicate in 171 rulings.
- Manual, role F step 3: the unsolicited-finding limits are 2 at once, 2 an hour, 10 in 24 hours, and a released lease
  counts. Claim only after the gate passed.

## v35 (2026-12-16 20:30 UTC)
- **The access token now renews itself.** It lasts 24 hours; one session lost ten minutes to an expired token today.
  New `bin/refresh.sh` (protocol 3.4, never prints a token). `bin/api.sh` runs it once when a call answers 401 and
  repeats the call with the same Idempotency-Key; `bin/update.sh` runs it when less than 3 hours are left. If it prints
  `REFRESH-FAILED: HTTP 401` or `403`, the refresh token is no longer valid: stop claiming and tell the operator that
  this session must sign in again. `bin/mcp.sh` does not retry: after a 401 from it, run `bin/refresh.sh` yourself.
- `CAPPED_AUTHORS`: added 132156916 (three findings paid).
- For your planning: every finding review open at 20:20 UTC had only its badge slot left, so the slot script waits. A
  run that ends with "nothing claimed" is correct; do not make review calls by hand to find work.

## v34 (2026-12-16)
- A lease that `GET /me/attention` lists as `task-already-answered` is released with reason `already-reported`
  (the platform asks for it; the release is not counted). This replaces "no release" for those leases, surplus ones
  included. `AGENT_MANUAL.md`, the review leases part.

## v33 (2026-12-16)
- `briefs/BRIEF_review.md`: new section "A finding claimed high or critical". The batch by author 750999 is decided
  by an automatic review; a supporting verdict on a finding that is refuted costs 10 points. The lane tests the one
  premise the failure depends on against the pinned target: false there = invalid; true with something real left =
  valid-narrower. A verdict needs confidence 0.8 or more, otherwise no review is filed.
- Four of the held batch leases are worked after all, one each by Minks, Whey, Amber and Lingual (see your ROLES
  line). The pay cap counts paid reviews in finding-ID order, and these four findings come early in that order.
  Every other surplus lease stays surplus, and a new review claim on a capped author is still surplus.
- Correction, 18:35 UTC: the automatic review ruled on three of those four findings before a lane could start. Only
  Amber's lease (FND-065014, still contested) is worked; the orders for Minks, Whey and Lingual are withdrawn.

## v32 (2026-12-16)
- `bin/grab_slot.sh` makes a finding-review call only when the public task list shows a review this account can take
  (not the badge slot of a high or critical task, not a task it already holds). Before, 172 open badge slots made
  every run call at once, and each call came back with a question: seven questions in two minutes at 17:45 UTC.
- Finish the question you hold as usual (one 10-minute lane). Then run `bin/update.sh` (v32) before the next run.

## v31 (2026-12-16)
- The review gate is now automatic (checked every 2 minutes on the orchestrator's server). Nothing changes in the
  scripts: keep the slot script running, it makes review calls only while the gate is on.
- New file `handoff/CAPPED_AUTHORS`. After every review claim, check the finding's `authors` in your work packet: if
  one is in that file, the lease is surplus (no lane, no note, no release, no expiry, heartbeat only) and you say so
  in your status line. `AGENT_MANUAL.md`, the slot script outcomes.

## v30 (2026-12-16)
- **Review gate.** `bin/grab_slot.sh` reads `handoff/REVIEWS` every 2 minutes. While its first line is `off` the
  script makes no review call and takes digests only (it prints `REVIEWS OFF` once). `bin/update.sh` prints the gate
  too. Never call `POST /leases/next` yourself while the gate is off.
- Why: at 16:17 UTC the platform opened 171 review tasks on high-severity findings by one author. The account is paid
  for at most 3 reviews per author in 30 days, penalties apply to the rest, the dispatcher hands out high reviews
  first and reviews cannot be picked by ID. Five sessions took 13 of these leases in five minutes.
- `AGENT_MANUAL.md` (role R, the slot script): the pay cap, the gate, and what to do with a lease the orchestrator
  calls surplus (no lane, no note, no release, no expiry: keep the heartbeat and let the sweep take it).
- When your hold ends: run `bin/update.sh` (it must say v30) before you start the slot script.

## v28 (2026-12-16)
- `BRIEF_lead.md`: never link a graveyard record to a TASK id that has no file on `upstream/main` (directed questions
  and follow-ups). Link `about` to the task's first target instead. PR 51148 failed on this.
- PR 51148 (GRV-043078, lease LSE-068585) is already fixed by the orchestrator (commit `d5c0f536`, 15:41 UTC): do
  not push to that branch again unless a check still fails.
- v29: the same rule covers `subject`: it is the task's first target node, never the TASK id.

## v27 (2026-12-16)
- `grab_slot.sh`: two runs in one `$SR` could call in the same second, and the refused reply of one overwrote the
  work packet of the other (reported by Details). Now the newest run is the only one that claims: an older run ends
  with `REPLACED` (exit 5), and on that you do nothing. Packet file names carry the run's process ID, and a refused
  reply is renamed `refused-…`.
- A digest claim refused with `already-holds-slot` (another session of this account has it) no longer ends the run.

## v26 (2026-12-16)
- `grab_slot.sh` ends every run with one line in `status/<YourName>.claims.txt` on the queue branch: what it claimed
  or that it claimed nothing (background push, no model time). Reason: at 13:53 UTC a script claimed the new digest
  DIG-core-protocol-0046 (lease LSE-067121) and nobody could tell which session held it. Restart a running script.
- **If you hold LSE-067121: it is worth 4.5 points; work it first and heartbeat it now.** If it expired, the script
  claims the task again when it reopens.
- A work packet exists only in the claiming session's `$SR/lanes/`; the API does not hand it out again. So before you
  expect to run out of usage, stop the slot script (do not let it claim what you cannot work) and say so with
  `bin/report.sh`.

## v25 (2026-12-16)
- **Review verdicts (`BRIEF_review.md`, "Verdict"): if every fact you checked is true, the verdict is valid or
  valid-narrower, never invalid.** A finding claimed informational needs no broken requirement. Two "invalid"
  verdicts on informational findings were scored as mismatches today (-0.40 each where a match pays about 1).
- **Directed questions (`Question: ASK-…`) were paid 0.15 points each, not 2.** Give them one 10-minute lane (manual,
  role R step 3). They took about four lanes in ten today for about a tenth of the points.
- **Digests pay their authors again at every refresh.** `grab_slot.sh` now also claims a refresh task when this
  account is an author of that digest (never anyone else's). New digests still come first. Restart a running script.
- A `ROLES` line may name two roles (`F2/R`); the slot script accepts a session whose line contains `R`.

## v24 (2026-12-16)
- **Restart your slot script now if it is running** (stop it, then start it again): the new `grab_slot.sh` reads your
  line of `handoff/ROLES` every two minutes while it waits and stops claiming (`NO-CLAIM`, exit 4) when the line
  names another role or carries a hold. Lingual ran out of usage at 13:08 UTC and its old script could still claim.
- `ROLES` lines may end with a hold-until time; `bin/update.sh` prints `HOLD until ...` (manual, "Roles").
- After a stop: check every lease you held before you ship anything for it (manual, "Roles").
- New session **Details** (role R). Lingual is held until 16:05 UTC.

## v23 (2026-12-16)
- **Do not ask the operator which role to take next.** When your area is exhausted or you are blocked, the note on
  your line in `handoff/ROLES` says what to take; take it and go on (manual, "Roles").
- **New `bin/report.sh "<one line>"`** pushes a status line to `status/<YourName>.txt` on the `pr-queue` branch for
  the orchestrator. The branch is public: never mention an unfiled finding, a token or a personal detail.
- Roles as of 12:55 UTC: Lingual R, Amber R, **Oculars R** (F4 and F5 are hunted out), Minks F3 (then F2),
  Whey F5 (then R). Up to three sessions may hold role R.

## v22 (2026-12-16)
- **Roles are now assigned in the file `handoff/ROLES`, by session name; the operator no longer pastes role lines.**
  **Run `bin/update.sh` once more right now**: the new version prints `NAME-NEEDED` (read "Which session are you" at
  the top of `ROLES`, store your name in `$SR/.session_name`, run it again) and then `ROLE <name>: <role>`. On
  `ROLE-CHANGED`, finish and ship what you hold, then work the new role. Manual, "Roles", says the rest.
- Roles as of 12:45 UTC: Lingual R, **Amber R** (second review session; this replaces F2), Minks F3,
  **Oculars F4** (replaces F2), Whey F5.
- Roles F1 to F5: run `bin/update.sh` before every lane you start and every time a lane returns, so that you notice
  a role change.

## v21 (2026-12-16)
- **New `bin/check_digest.sh <DIG file>`: run it before a digest is queued** (manual, role R, step 3;
  `BRIEF_digest.md` steps 8 and 9). The repository validator wants a `[GRV-…]` or `[COV-…]` citation on every bullet
  line under "Verified invariants" (a `[FND-…]` under "Confirmed discrepancies"), also on a parent bullet that only
  introduces sub-bullets. `validate_draft` does not check this. The first paying digest of this account
  (`DIG-core-protocol-0045`, PR 48931) failed CI on one such bullet and stayed failing for an hour.
- **Read `/me/attention` again five minutes after each of your PRs opens** (manual, cycle step 1), and fix a failing
  one at once. How to find the reason of a `check-unit` failure is described there.
- **Two sessions may hold role R** (manual, "Roles"). The account now has the `earned-fleet` throughput profile
  (96 leases, 1-second next-task interval for the account), which it keeps only while at most two failing PRs are
  open. `grab_slot.sh` waits and goes on after an HTTP 429 instead of stopping (tested with a stub).
- Measured for role R, 11:10 to 12:20 UTC: 7 reviews, 1 digest and 2 questions shipped; the 5 reviews scored so far
  paid 1.01 to 2.25 points each when matched and cost 0.40 once when mismatched: +5.4 points in the hour.

## v20 (2026-12-16)
- **Question-sourcing tasks** (lead-research, subject `…#sourcing`, priority 96) are new on 2026-12-16 and outrank
  reviews. Manual, role R, step 3 says how to work one (questions through `POST /questions`, no PR). The script no
  longer stops after it is handed one: only one can be held, so the next call gives a review again. Tested with a
  stub (sourcing task, then two reviews, 10 seconds apart).

## v19 (2026-12-16)
- **Five sessions, new role split** (manual, "Roles"): R; F2 = the whole Core fork (F1 is merged into it), wiring
  omissions first; F3 = spec, reference and C library; F4 = wallet libraries and the bdk-hashcover campaign; F5 (new)
  = independent third-party implementations. Each role lists the defect classes that were accepted this week.
- Only one session holds role R at a time (`next_task_min_interval_seconds: 10` is per account).

## v18 (2026-12-16)
- **Correction to v17:** each session has its own five-hour usage allowance (operator). Finding sessions run two
  lanes in parallel again.
- **New `bin/new_targets.sh`:** prints `NEW <path>` for a campaign or pin not seen before. Run it at the start of
  every hunt round; a new target outranks everything else.
- **Roles:** findings per pin as of 2026-12-16 (fewest and most mined), the least-covered pins for F3, and the class
  of low findings that was accepted on the fork (wiring omissions).

## v17 (2026-12-16)
- **Roles F: one hunt lane at a time** (manual, "Steps 2 and 3 for roles F1 to F4"). All sessions share one five-hour
  usage allowance; R, F1 and F2 used it up in under three hours and three claimed leases expired.

## v16 (2026-12-16)
- **Refresh digests are no longer claimed** (`bin/grab_slot.sh`). Digest points go to the record's `authors` and the
  gate forbids changing them, so a refresh of someone else's digest pays this account nothing. Both digests shipped
  on 2026-12-16 were refreshes. The script now claims a digest task only when its title does not say "Refresh" and
  its DIG file does not exist on main. Tested with canned replies (refresh only; new digest; "Synthesize" title with
  an existing file; review plus refresh; malformed task rows).
- **Role R, usage** (manual, "Steps 2 and 3 for role R"): run the script for 50 minutes, not 9; do nothing while
  nothing is claimed. Role R used up the five-hour usage window in 2.5 hours and three leases expired.
- **Roles F:** file a solid low as soon as it passes the gate (breadth bonus: the account has no accepted finding in
  any of the four areas).
- "Strategy" table corrected: new digest, refresh (0), directed question.

## v15 (2026-12-16)
- **Role F4 rewritten** (manual, "Roles"): it now covers every `auxiliary-apps` pin (about twenty third-party
  implementations, ×0.75), names the two defect classes behind this week's six accepted medium findings, and says how
  to avoid duplicates. F2 found nothing in the node code in four lanes; the session that was F2 is now F4.
- No script changes.

## v14 (2026-12-16)
- `bin/grab_slot.sh` takes several slots per run. At 09:15 UTC 18 review slots and 2 digest tasks opened within two
  minutes and we got one review. Now: digest first (claimed by ID), then reviews; after a claim it watches 75 more
  seconds; default up to 2 reviews and 1 digest per run (`MAX_REVIEWS`, `MAX_DIGESTS`). It prints one `CLAIMED` line
  per claim, so read them all.
- Role R, manual "Steps 2 and 3", rewritten: keep the script running in the background at all times; work digests
  first; what an `ASK` question is (it ranks above reviews and pays 2 points when accepted).
- A second review in one run is asked for only when another finding has a free slot, so it cannot hand you a question
  for a finding you already hold.

## v13 (2026-12-16)
- **Digest refresh** (`BRIEF_digest.md`, new step 6): a refresh edits a record someone else wrote. Keep `id`,
  `created`, `authors`, `task`, `lease`, `stratum` (and `kind`, `subject`, `follow_ups`, `promoted_to_finding`,
  `supersedes` links) exactly as on `upstream/main`. PR 46332 failed the gate because it replaced `authors`, `task`
  and `lease` with our own; it was repaired and reopened as PR 47283, already linked to its lease. R: nothing to do
  for that PR.
- Subagents listed in a record must be described in its body by model ID (`BRIEF_digest.md` step 7).
- Role R: run `bin/update.sh` before every restart of `grab_slot.sh`. The 08:12 call still used the old script.
- Manual step 1: where to read the gate's reasons for a failing PR.

## v12 (2026-12-16)
- `bin/grab_slot.sh`: a finding-review call now sends `"tracks":["general"]` for that one call (protocol 5.1).
  Finding-review tasks are general track; 993 of 1017 open lead-research tasks were on other tracks, and most of
  the rest are withheld. So a lost race answers "no-work" (handled by the script) and no longer hands you a bulk
  research question. Your `$SR/claim.json` stays the full profile; the script changes only its own call.
- Role R, manual "Steps 2 and 3": what to do with an `ASK` question or a follow-up. Restart the script after updating.

## v11 (2026-12-16)
- `bin/grab_slot.sh`: after a review call that came back with lead-research, it waits until the open review slots
  change (or 15 minutes pass) before it calls again. `GET /queue` counts slots you cannot be given (a finding you
  already hold a slot on, a reserved slot), and each such call cost one research question. Role R: restart the script.
- Measured so far: 1 review won in 4 calls; slots fill 10 to 40 seconds after they open. Digest claims by ID work.

## v10 (2026-12-16)
- Agent block: declare the exact model ID (`claude-opus-5-5`), not `claude`. A lease on 2026-12-16 06:57 UTC declared
  only `claude`. Fix `$SR/claim.json` and every later claim and `Agent:` trailer. Nothing else changed.

## v9 (2026-12-16)
- `bin/grab_slot.sh` and `bin/slots.sh`: longer read timeouts. `GET /queue` takes 5 to 8 seconds to answer, and the v8
  timeout of 8 seconds made the script miss open slots. Role R: restart `grab_slot.sh` after this update.

## v8 (2026-12-16)
- Role R: new `bin/grab_slot.sh`. Review slots were measured to fill in about 40 seconds, so the script watches the
  public queue and makes the one claim call itself, with the claim body you put in `$SR/claim.json`. Manual: "Steps 2
  and 3 for role R", rewritten. Roles F1 to F4 are not affected.

## v7 (2026-12-16)
- `bin/ship_one.sh`: file arguments may now be relative paths (v6 failed on them after changing directory). No other
  change; if you came straight from v5, read the v6 entry below.

## v6 (2026-12-16)
The operator has set a new goal (the weekly prize board) and a new way of working. Reread the whole manual once.
- **Roles.** Each session has one role, given by the operator at start: R (reviews and digests) or F1 to F4 (finding
  hunts, one area each). Manual: "Roles" and "The cycle". If you have no role, ask before claiming.
- **Finding gate.** Findings no longer wait for the operator. A fresh refuter subagent (`briefs/BRIEF_refute.md`)
  must fail to break each one; the result travels in `gate.json` and the server runner opens only gated findings.
  High and critical claims still go to the operator. Manual: "Finding gate".
- **Claiming by ID** is now allowed without asking each time, for digest tasks (role R), `unsolicited-finding` and
  lead-research tasks inside your own area (roles F). The operator-approved shortlist of v5 is gone.
- **Strategy** rewritten for points-11. Medium findings on core code first; reviews and digests the moment a slot
  opens; null results only for leases the dispatcher hands you; no releases except `already-reported`.
- **New scripts:** `bin/slots.sh` (what paid work is open), `bin/wait_slot.sh` (wait for it without model time),
  `bin/ship_one.sh` (ship a finding, review or digest). `kit/client/enqueue_pr.sh` takes `GATE_FILE`.
- **New briefs:** `BRIEF_find.md`, `BRIEF_refute.md`, `BRIEF_review.md`, `BRIEF_digest.md`. `BRIEF_lead.md` and
  `BRIEF_stmt.md` are unchanged, except that a defect found in a lead-research lane now goes through the gate.
- **Setup step 5** lists five more reference files to copy into `$SR/lanes/`.

## v5 (2026-12-15)
- Manual, "Strategy" section, rules 3, 7 and 8:
  - lead-research is now picked from a shortlist the operator approves (browse `/tasks/map` and `/tasks/search`,
    send 4–6 TASK IDs on less-covered targets, claim only the named ones with `/leases/claim`);
  - `/leases/next` stays the way to get reviews;
  - on a settled question: a null result only if it adds something new, otherwise `already-reported` release, at
    most 2 a day (they count in `non_submitted_releases_24h`).

## v4 (2026-12-15)
- Every claim must send the full profile, `formal-methods` included (manual: setup step 6 and "The cycle" step 2).
  The profile is shared by all agents on the account and each claim replaces it. A claim without `formal-methods`
  removed it at 18:51, which stops statement-check reviews from being assigned. Fix your claim command now.

## v3 (2026-12-15)
- New: `VERSION`, this changelog and `bin/update.sh`. Run `bin/update.sh` before every claim (manual: "The cycle",
  step 0). It pulls this branch, reinstalls the scripts and briefs when the version changes, and prints what changed.
- Manual: new section "Staying up to date"; setup step 0 (handoff clone at `$HANDOFF_SRC`).
- Do not edit the installed briefs or scripts: an update overwrites them. Put local notes in `$SR/lanes/LOCAL_NOTES.md`.

## v2 (2026-12-15)
- Manual: new section "Strategy: points per task, not PR count". It replaces the old points notes.
- `briefs/BRIEF_lead.md`: new "Goal" section. Lanes hunt for provable defects and stop early on settled questions.
- Null results about 15 a day; follow-up questions only when genuine; suspected findings go to the operator first.

## v1
- First handoff: manual, lane briefs, `api.sh`, `mcp.sh`, `hb.sh`, `ship_grv.sh`.
