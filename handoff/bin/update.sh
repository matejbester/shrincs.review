#!/bin/bash
# update.sh: pull the handoff, reinstall scripts and briefs when VERSION changed, print the new changelog entries,
# and (since v22) print this session's role from the handoff file ROLES on every run.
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

# Roles (since v22): the orchestrator assigns them in $H/ROLES by session name, so the operator does not have to paste
# a line into each session. This prints the role on every run and says when it changed. The session's name is kept in
# $SR/.session_name and the last role it was told in $SR/.role.
role_report() {
  local F="$H/ROLES" name line role since note old
  [ -r "$F" ] || return 0
  name=$(head -1 "$SR/.session_name" 2>/dev/null | tr -dc 'A-Za-z0-9_-')
  if [ -z "$name" ]; then
    echo "NAME-NEEDED: this session has no name yet. Read \"Which session are you\" at the top of $F, then run:"
    echo "  echo <YourName> > $SR/.session_name && $SR/bin/update.sh"
    return 0
  fi
  line=$(grep -v '^#' "$F" | awk -F'|' -v n="$name" 'tolower($1)==tolower(n) {print; exit}')
  if [ -z "$line" ]; then
    echo "ROLE-UNKNOWN: no line for \"$name\" in $F. Keep your current role and tell the operator."
    return 0
  fi
  local hold
  IFS='|' read -r _ role since note hold <<< "$line"
  hold=$(printf '%s' "${hold:-}" | tr -dc '0-9T:-')
  old=$(head -1 "$SR/.role" 2>/dev/null | tr -dc 'A-Za-z0-9_-')
  echo "ROLE $name: $role (since $since UTC). $note"
  if [ -n "$hold" ]; then
    if [ "$(date -u +%Y-%m-%dT%H:%M)" \< "$hold" ]; then
      echo "HOLD until $hold UTC: claim nothing before then (the slot script refuses too). Finish and ship what you hold."
    else
      echo "(a hold until $hold UTC has passed: you may claim again)"
    fi
  fi
  if [ "$(head -1 "$H/REVIEWS" 2>/dev/null | tr -dc 'a-z')" = off ]; then
    echo "REVIEWS OFF (the orchestrator's gate): $(sed -n 2p "$H/REVIEWS" | cut -c1-300)"
    echo "  The slot script takes digests only while this holds. Do not call POST /leases/next yourself."
  fi
  if [ "$role" != "$old" ]; then
    echo "ROLE-CHANGED ${old:-(none recorded)} -> $role. If $role is not the role you are working now: start nothing new"
    echo "  for the old role, finish and ship what you hold (never release a lease), then reread \"Roles\" and the steps"
    echo "  for role $role in $H/AGENT_MANUAL.md and go on in the new role. Tell the operator in one line."
    echo "$role" > "$SR/.role"
  fi
}
# Access token (since v35): it lasts 24 hours. Renew it here when less than 3 hours are left, so that no script meets a
# 401 in the middle of a claim. bin/api.sh also renews it by itself on a 401. Nothing is printed unless it renews or fails.
token_check() {
  local F="$SR/shrincs/tokens.json" left
  [ -r "$F" ] && [ -x "$SR/bin/refresh.sh" ] || return 0
  left=$(python3 -I -c '
import json,sys,datetime
try:
    e=json.load(open(sys.argv[1])).get("access_expires_at")
    t=datetime.datetime.fromisoformat(e.replace("Z","+00:00"))
    print(int((t-datetime.datetime.now(datetime.timezone.utc)).total_seconds()))
except Exception:
    print("")' "$F" 2>/dev/null)
  [ -n "$left" ] || return 0          # no expiry recorded: api.sh handles the 401 when it comes
  if [ "$left" -lt 10800 ]; then "$SR/bin/refresh.sh"; fi
}
NEW=$(tr -dc 0-9 <"$H/VERSION")
OLD=$(cat "$SR/handoff.version" 2>/dev/null | tr -dc 0-9); OLD=${OLD:-0}
if [ "$NEW" = "$OLD" ]; then echo "handoff up to date (v$NEW)"; token_check; role_report; exit 0; fi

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
token_check
role_report
