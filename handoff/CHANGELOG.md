# Handoff changelog

Newest first. `bin/update.sh` prints every entry newer than the version you last installed. Reread each file an
entry names before your next claim, then tell your operator in one line what changed.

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
