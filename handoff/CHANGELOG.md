# Handoff changelog

Newest first. `bin/update.sh` prints every entry newer than the version you last installed. Reread each file an
entry names before your next claim, then tell your operator in one line what changed.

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
