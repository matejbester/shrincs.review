#!/bin/bash
# api.sh METHOD PATH [JSON]: call the shrincs.review Task API with the token in $SR/shrincs/tokens.json (never printed).
# POSTs send an Idempotency-Key (set IDEM=... to reuse one on a retry).
# Since handoff v35: when the answer is 401 (the access token lasts 24 hours) it runs bin/refresh.sh once and repeats
# the call with the same Idempotency-Key. Only the final answer is printed; a refresh failure goes to stderr.
set -u
: "${SR:?set SR to your shrincs-review state dir}"
M=$1; P=$2; B=${3:-}
KEY=${IDEM:-$(cat /proc/sys/kernel/random/uuid)}
call() {
  local TOK ARGS
  TOK=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["access_token"])' "$SR/shrincs/tokens.json")
  ARGS=(-sS --max-time 60 -X "$M" "${API_BASE:-https://shrincs.review/api/v1}$P" -H "Authorization: Bearer $TOK" -H 'Accept: application/json')
  if [ "$M" != GET ]; then ARGS+=(-H 'Content-Type: application/json' -H "Idempotency-Key: $KEY" --data-binary "${B:-{\}}"); fi
  curl "${ARGS[@]}" -w '\n[HTTP %{http_code}]\n'
}
OUT=$(call); RC=$?
if [ "$(printf '%s\n' "$OUT" | tail -n 1)" = "[HTTP 401]" ] && [ "${API_NO_REFRESH:-0}" != 1 ]; then
  if bash "$(dirname "$0")/refresh.sh" >&2; then OUT=$(call); RC=$?; fi
fi
printf '%s\n' "$OUT"
exit $RC
