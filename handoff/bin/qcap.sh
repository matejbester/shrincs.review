#!/bin/bash
# qcap.sh: is the account's question pay capped for today? (since handoff v38)
# Prints two lines: "open" or "capped", then the reason. No token, no model time: it reads handoff/QCAP on the queue
# branch, which the orchestrator's server job rewrites from the account's ledger every 5 minutes.
#   capped = today's null-result pay has reached the daily cap (6 points per UTC day for the whole account), so a
#            further question answer earns nothing until 00:00 UTC. Run the question lane on Sonnet 5.5 (manual,
#            role R, "Question lanes while the cap is reached").
#   open   = answers are still paid: run the lane on your session model as before.
# No file, no clone or no network: prints "open" (the safe side).
set -u
: "${SR:?set SR}"
src=${HANDOFF_SRC:-$SR/handoff-src}; out=""
if [ -d "$src/.git" ]; then
  git -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=20 -C "$src" fetch -q origin pr-queue 2>/dev/null \
    && out=$(git -C "$src" show FETCH_HEAD:handoff/QCAP 2>/dev/null | head -2)
fi
case "$(printf '%s\n' "$out" | head -1 | tr -dc 'a-z')" in
  capped|open) printf '%s\n' "$out";;
  *) printf 'open\nno QCAP state readable: treat as open\n';;
esac
