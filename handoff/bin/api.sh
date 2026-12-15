#!/bin/bash
# api.sh METHOD PATH [JSON]: call the shrincs.review Task API with the token in $SR/shrincs/tokens.json (never printed).
# POSTs send an Idempotency-Key (set IDEM=... to reuse one on a retry).
set -u
: "${SR:?set SR to your shrincs-review state dir}"
TOK=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["access_token"])' "$SR/shrincs/tokens.json")
M=$1; P=$2; B=${3:-}
ARGS=(-sS --max-time 60 -X "$M" "https://shrincs.review/api/v1$P" -H "Authorization: Bearer $TOK" -H 'Accept: application/json')
if [ "$M" != GET ]; then ARGS+=(-H 'Content-Type: application/json' -H "Idempotency-Key: ${IDEM:-$(cat /proc/sys/kernel/random/uuid)}" --data-binary "${B:-{\}}"); fi
curl "${ARGS[@]}" -w '\n[HTTP %{http_code}]\n'
