#!/bin/bash
# update.sh: pull the handoff, reinstall scripts and briefs when VERSION changed, print the new changelog entries.
# Run it before every claim. Exit 0 = up to date or updated; exit 1 = the pull failed (keep working on the old version
# and tell the operator).
# Env: SR (state dir), HANDOFF_SRC (clone of the handoff repo, default $SR/handoff-src),
#      AGENT_TOOL, AGENT_MODEL, AGENT_SUBMODEL (lane model, default $AGENT_MODEL), KIT (optional pr-queue kit copy).
set -u
: "${SR:?set SR}" "${AGENT_TOOL:?set AGENT_TOOL}" "${AGENT_MODEL:?set AGENT_MODEL}"
SRC=${HANDOFF_SRC:-$SR/handoff-src}
SUB=${AGENT_SUBMODEL:-$AGENT_MODEL}
if ! git -C "$SRC" pull -q --ff-only 2>"$SR/handoff-pull.err"; then
  echo "UPDATE-FAILED: git pull in $SRC failed (see $SR/handoff-pull.err). Continue on the installed version."
  exit 1
fi
H=$SRC/handoff
NEW=$(tr -dc 0-9 <"$H/VERSION")
OLD=$(cat "$SR/handoff.version" 2>/dev/null | tr -dc 0-9); OLD=${OLD:-0}
if [ "$NEW" = "$OLD" ]; then echo "handoff up to date (v$NEW)"; exit 0; fi

mkdir -p "$SR/bin" "$SR/lanes"
for f in "$H"/bin/*.sh; do install -m 755 "$f" "$SR/bin/$(basename "$f")"; done
for f in "$H"/briefs/*.md; do
  sed -e "s#\$SR#$SR#g" -e "s#<your tool>#$AGENT_TOOL#g" -e "s#<your model>#$AGENT_MODEL#g" \
      -e "s#<subagent model>#$SUB#g" "$f" >"$SR/lanes/$(basename "$f")"
done
if [ -n "${KIT:-}" ] && [ "$(cd "$KIT" 2>/dev/null && pwd -P)" != "$(cd "$SRC/kit" && pwd -P)" ]; then
  mkdir -p "$KIT/client" && install -m 755 "$SRC"/kit/client/*.sh "$KIT/client/"
fi
echo "$NEW" >"$SR/handoff.version"

echo "UPDATED handoff v$OLD -> v$NEW. Changes since v$OLD:"
awk -v old="$OLD" '/^## v[0-9]+/ { v = substr($2, 2) + 0; show = (v > old) } show' "$H/CHANGELOG.md"
echo "Reread the files named above (the manual is $H/AGENT_MANUAL.md), tell the operator in one line, then continue."
