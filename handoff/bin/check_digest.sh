#!/bin/bash
# check_digest.sh DIGEST_FILE
# Local copy of the citation rules the repository validator applies to a digest body (checker/src/knowledge-web.ts,
# read 2026-12-16). validate_draft does not apply them, so a draft can come back ok:true and still fail CI: on
# 2026-12-16 a digest sat failing for an hour over one bullet. The rules work line by line:
#   - under "## Verified invariants" (or "## What holds"), every line that starts with "- " needs a [GRV-...] or
#     [COV-...] citation ON THAT LINE. A parent bullet that only introduces sub-bullets counts as a bullet, and so does
#     each sub-bullet. A citation on the next line does not count;
#   - under "## Confirmed discrepancies" (or "## What breaks"), every such line needs a [FND-...] citation on that line;
#   - a bullet that starts with "None", "No accepted" or "Nothing" is exempt;
#   - every bracketed record ID in the body must be one of the digest's `records`, `cross_stratum_refs` or `targets`
#     (a curated graph node ID is also allowed; this script cannot see those, so it only warns for SPC/COD/CON/IMP IDs).
# "###" sub-headings stay inside their "##" section. Prints each offending line with its line number.
# Exit 0 = clean. Exit 1 = at least one error. Exit 3 = the file could not be read as a digest.
set -u
F=${1:?usage: check_digest.sh DIGEST_FILE}
[ -r "$F" ] || { echo "cannot read $F"; exit 3; }
python3 -I - "$F" <<'PY'
import re, sys
try:
    text = open(sys.argv[1], encoding="utf-8").read().replace("\r\n", "\n").replace("\r", "\n")
except Exception as e:
    print("cannot read file:", e); sys.exit(3)
m = re.match(r"---\n(.*?)\n---\n", text, re.S)
if not m:
    print("no front matter found"); sys.exit(3)
front, body = m.group(1), text[m.end():]
first_body_line = text[:m.end()].count("\n") + 1
CITE = re.compile(r"\[((?:FND|GRV|COV|TASK|SPC|COD|CON|IMP|DIG|TOP)-[A-Za-z0-9-]+)\]")
# every quoted or bare record ID in the front matter counts as declared (records, cross_stratum_refs, targets, links)
declared = set(re.findall(r"\b((?:FND|GRV|COV|TASK|SPC|COD|CON|IMP|DIG|TOP)-[A-Za-z0-9-]+)", front))
RULES = {
    "confirmed discrepancies": (("FND-",), "a finding ID, e.g. [FND-000001]"),
    "what breaks": (("FND-",), "a finding ID, e.g. [FND-000001]"),
    "verified invariants": (("GRV-", "COV-"), "a graveyard or coverage ID, e.g. [GRV-000001]"),
    "what holds": (("GRV-", "COV-"), "a graveyard or coverage ID, e.g. [GRV-000001]"),
}
errors, warns, section = [], [], None
for i, line in enumerate(body.split("\n")):
    n = first_body_line + i
    if line.startswith("## "):
        section = line[3:].strip().lower()
        continue
    for cid in CITE.findall(line):
        if cid not in declared:
            if cid.split("-")[0] in ("SPC", "COD", "CON", "IMP"):
                warns.append("line %d: [%s] is not in records, targets or cross_stratum_refs (allowed only if it is a curated graph node)" % (n, cid))
            else:
                errors.append("line %d: [%s] is not in records, targets or cross_stratum_refs (write an outside ID as a code span, without brackets)" % (n, cid))
    rule = RULES.get(section or "")
    if not rule:
        continue
    t = line.strip()
    if not t.startswith("- ") or re.match(r"^-\s*(none|no accepted|nothing)\b", t, re.I):
        continue
    if not any(c.startswith(rule[0]) for c in CITE.findall(t)):
        errors.append('line %d: bullet under "## %s" has no citation on its own line; add %s: %s' % (n, section, rule[1], t[:90]))
for w in warns:
    print("WARN", w)
for e in errors:
    print("ERROR", e)
print("check_digest: %d error(s), %d warning(s)" % (len(errors), len(warns)))
sys.exit(1 if errors else 0)
PY
