#!/bin/bash
# refresh.sh: renew the project access token (protocol 3.4: POST /auth/refresh with the refresh token) and store the
# reply in $SR/shrincs/tokens.json (mode 600). Since handoff v35.
# It prints one line: "refresh: ok, access token valid until <time>" or "REFRESH-FAILED: <why>". It never prints a token.
# Exit 0 = renewed (or another call renewed it within the last 2 minutes); exit 1 = not renewed.
# bin/api.sh runs it by itself, once, when a call answers 401, and bin/update.sh runs it when the token has less than
# 3 hours left. You rarely need to run it by hand.
# If it fails with HTTP 401 or 403 the refresh token itself is no longer valid (it lasts 30 days): stop claiming and
# tell the operator that this session must sign in again (protocol Part 3). Do not retry in a loop.
set -u
: "${SR:?set SR to your shrincs-review state dir}"
F="$SR/shrincs/tokens.json"
URL=${REFRESH_URL:-https://shrincs.review/api/v1/auth/refresh}
[ -r "$F" ] || { echo "REFRESH-FAILED: $F is not readable"; exit 1; }
exec 9>"$F.lock"
flock -w 90 9 || { echo "REFRESH-FAILED: another refresh holds the lock"; exit 1; }
# Several scripts can meet a 401 at the same moment: only the first one refreshes.
if [ "${REFRESH_FORCE:-0}" != 1 ] && [ -e "$F.refreshed" ] && [ $(( $(date +%s) - $(stat -c %Y "$F.refreshed") )) -lt 120 ]; then
  echo "refresh: ok, renewed a moment ago by another call"; exit 0
fi
T=$(mktemp "$SR/shrincs/.refresh.XXXXXX") || { echo "REFRESH-FAILED: no temp file"; exit 1; }
chmod 600 "$T"; trap 'rm -f "$T"' EXIT
CODE=$(python3 -I -c '
import json,sys
print(json.dumps({"refresh_token": json.load(open(sys.argv[1]))["refresh_token"]}))' "$F" 2>/dev/null \
  | curl -sS --max-time 60 -X POST "$URL" -H 'Content-Type: application/json' -H 'Accept: application/json' \
      -H "Idempotency-Key: $(cat /proc/sys/kernel/random/uuid)" --data-binary @- -o "$T" -w '%{http_code}' 2>/dev/null)
if [ "$CODE" != 200 ]; then
  echo "REFRESH-FAILED: HTTP ${CODE:-none} from /auth/refresh (401 or 403: this session must sign in again, tell the operator)"
  exit 1
fi
python3 -I - "$F" "$T" <<'PY'
import json, os, sys
f, t = sys.argv[1], sys.argv[2]
try:
    old = json.load(open(f)); new = json.load(open(t))
except Exception as e:
    print("REFRESH-FAILED: the reply or the token file is not JSON (%s)" % type(e).__name__); sys.exit(1)
if not isinstance(new, dict) or not isinstance(new.get("access_token"), str) or not new["access_token"]:
    print("REFRESH-FAILED: the reply has no access_token"); sys.exit(1)
old.update(new)                      # keeps fields the reply does not repeat (for example the refresh token)
tmp = f + ".new"
fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd, "w") as h:
    json.dump(old, h)
os.replace(tmp, f)
print("refresh: ok, access token valid until %s" % (old.get("access_expires_at") or "about 24 hours from now"))
PY
RC=$?
[ $RC = 0 ] && : > "$F.refreshed"
exit $RC
