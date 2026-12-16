#!/bin/bash
# new_targets.sh
# Prints "NEW <path>" for every campaign or pin file on upstream main that this session has not seen before.
# New code is where findings are: the bdk-hashcover campaign opened on 2026-12-16 at 00:47 UTC, and three medium
# findings on it were accepted five hours later. Run it at the start of every hunt round (roles F2 to F5).
# It reads three public listings (no token, no claim). The first run only records what exists.
# Exit 0 = listings read (NEW lines, or nothing new). Exit 3 = a listing could not be read; nothing was recorded.
set -u
: "${SR:?set SR}"
RAW=${NT_RAW_URL:-https://raw.githubusercontent.com/shrincsnet/shrincs.review/main}
API=${NT_API_URL:-https://api.github.com/repos/shrincsnet/shrincs.review/contents}
SEEN="$SR/.targets_seen"; NOW="$SR/.targets_now"
CUR=$(curl -sS --max-time 20 "$RAW/baseline/CURRENT" 2>/dev/null | tr -dc 'A-Za-z0-9' | head -c 12)
case "$CUR" in R[0-9]*) ;; *) echo "could not read baseline/CURRENT"; exit 3;; esac
: > "$NOW"
for d in campaigns baseline/external "baseline/$CUR"; do
  curl -sS --max-time 25 "$API/$d" 2>/dev/null | python3 -I -c '
import json,re,sys
d=json.load(sys.stdin)
assert isinstance(d,list) and d
for e in d:
    n=str(e.get("name") or "")
    if re.fullmatch(r"[A-Za-z0-9._-]{1,80}",n): print(sys.argv[1]+"/"+n)' "$d" >> "$NOW" 2>/dev/null \
    || { echo "could not read the listing of $d (try again in a few minutes)"; rm -f "$NOW"; exit 3; }
done
if [ ! -f "$SEEN" ]; then
  sort -u "$NOW" > "$SEEN"; rm -f "$NOW"
  echo "first run: $(wc -l < "$SEEN") targets recorded, baseline $CUR"; exit 0
fi
sort -u "$NOW" | comm -13 "$SEEN" - | sed 's/^/NEW /'
sort -u "$NOW" "$SEEN" -o "$SEEN"; rm -f "$NOW"
exit 0
