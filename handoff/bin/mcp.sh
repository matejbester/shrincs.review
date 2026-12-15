#!/bin/bash
# mcp.sh TOOL JSON_ARGS: call the read-only shrincs.review MCP endpoint (needs both Accept types).
# Example: mcp.sh validate_draft "$(python3 -I -c 'import json,sys;print(json.dumps({"path":"graveyard/GRV-012345.md","content":open(sys.argv[1]).read()}))' draft.md)"
set -u
: "${SR:?set SR}"
TOK=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["access_token"])' "$SR/shrincs/tokens.json")
python3 -I -c 'import json,sys; print(json.dumps({"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":sys.argv[1],"arguments":json.loads(sys.argv[2])}}))' "$1" "$2" |
curl -sS --max-time 120 https://shrincs.review/api/v1/mcp -H "Authorization: Bearer $TOK" \
  -H 'Accept: application/json, text/event-stream' -H 'Content-Type: application/json' --data-binary @-
