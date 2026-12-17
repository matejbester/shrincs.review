#!/usr/bin/env python3
"""Helpers for pr_queue_runner.sh. Pure text checks only: never executes branch content.

Usage:
  pr_queue_lib.py parse  <entry.json> <expected_id>      -> prints branch\\ttitle\\treplace_closed\\tkind\\thold, writes body to $BODY_OUT
                                                            (kind: task | review | finding; hold: empty, or why the entry is held)
  pr_queue_lib.py paths  <branch> <title>                -> reads changed file names on stdin; exit 1 if one is not allowed
  pr_queue_lib.py count  <results_dir>                   -> prints how many finding PRs were opened today (UTC)
  pr_queue_lib.py retitle <entry.json> <expected_id>    -> prints branch\ttitle for a PR rename
  pr_queue_lib.py lint   <body_file>                     -> exit 1 with reason if the PR body breaks protocol F5
  pr_queue_lib.py result <out.json> <id> <branch> <status> <pr> <url> <message>
  pr_queue_lib.py pick   <gh_pr_list_json> <fork_owner> [repo] -> prints "<number> <state>" of this owner's PRs, newest first
"""
import json, os, re, sys, datetime

BRANCH_RE = re.compile(
    r"^(t/TASK-[0-9]{6}/[0-9]+|r/REV-[0-9]{6}|t/(?:TASK-[0-9]{6}|unsolicited-finding)/[0-9]+/FND-[0-9]{6})$")
FINDING_TYPES = ("sec", "math", "ambiguity", "discrepancy", "impl-bug", "vector-gap", "docs")
SEVERITIES = ("informational", "low", "medium", "high", "critical")
REVIEW_KINDS = ("finding-review", "object-review", "statement-check")
MAX_TITLE = 256
MAX_BODY = 60000


def die(msg):
    print(msg, file=sys.stderr)
    sys.exit(1)


def entry_id(branch):
    return branch.replace("/", "__")


def branch_kind(branch):
    if branch.startswith("r/"):
        return "review"
    return "finding" if "/FND-" in branch else "task"


def check_title(branch, title):
    if not isinstance(title, str) or not title.strip() or len(title) > MAX_TITLE or "\n" in title or "\t" in title:
        die("bad-title")
    # Protocol 6.4 PR titles (the gate fails "naming" otherwise).
    if branch_kind(branch) == "finding":
        fnd = branch.rsplit("/", 1)[1]
        m = re.match(r"^(FND-[0-9]{6}) ([a-z][a-z-]*): (.+)$", title)
        if not m or m.group(1) != fnd:
            die(f'bad-title: must be "{fnd} <type>: <claim summary>"')
        if m.group(2) not in FINDING_TYPES:
            die(f"bad-title: finding type {m.group(2)!r} is not one of {', '.join(FINDING_TYPES)}")
        if len(m.group(3)) > 70:
            die(f"bad-title: summary is {len(m.group(3))} chars, max 70")
    elif branch.startswith("t/"):
        task = branch.split("/")[1]
        m = re.match(r"^(TASK-[0-9]{6}) ([a-z][a-z-]*): (.+)$", title)
        if not m or m.group(1) != task:
            die(f'bad-title: must be "{task} <kind>: <summary>"')
        if len(m.group(3)) > 70:
            die(f"bad-title: summary is {len(m.group(3))} chars, max 70")
    else:
        rev = branch.split("/")[1]
        if not re.match(r"^" + re.escape(rev) + r" review of [A-Z]{3}-[A-Za-z0-9][A-Za-z0-9-]*: \S", title):
            die(f'bad-title: must be "{rev} review of <subject-id>: <verdict>"')


def check_gate(gate):
    """Findings only. The gate block records the refutation pass an agent ran before queueing (handoff manual,
    "Finding gate"). Returns "" when the finding may be opened, or the reason it is held; dies when it is invalid."""
    if not isinstance(gate, dict):
        die("gate-missing: a finding entry needs a gate block (handoff manual, Finding gate)")
    sev = gate.get("claimed_severity")
    if sev not in SEVERITIES:
        die("gate: claimed_severity missing or unknown")
    refs = gate.get("refutations")
    if not isinstance(refs, list) or not refs:
        die("gate: no refutations listed")
    for r in refs:
        if not isinstance(r, dict) or not str(r.get("model", "")).strip():
            die("gate: a refutation has no model")
        if r.get("verdict") != "survived":
            die(f"gate: a refutation verdict is {r.get('verdict')!r}, not 'survived'")
        if r.get("severity") not in SEVERITIES:
            die("gate: a refutation has no severity")
        if SEVERITIES.index(r["severity"]) < SEVERITIES.index(sev):
            die(f"gate: a refuter rated it {r['severity']}, below the claimed {sev}; lower the claim")
    need = 2 if SEVERITIES.index(sev) >= SEVERITIES.index("medium") else 1
    if len(refs) < need:
        die(f"gate: a {sev} claim needs {need} refutations, has {len(refs)}")
    if gate.get("duplicate_check") != "clear":
        die(f"gate: duplicate_check is {gate.get('duplicate_check')!r}, not 'clear'")
    max_auto = os.environ.get("MAX_AUTO_SEVERITY", "medium")
    if max_auto not in SEVERITIES:
        max_auto = "medium"
    if SEVERITIES.index(sev) > SEVERITIES.index(max_auto) and gate.get("approved_by") != "operator":
        return f'a {sev} claim is opened only with "approved_by": "operator" in the gate block'
    return ""


def paths(branch, title):
    """Changed file names on stdin. Each branch form may touch only its own record paths."""
    files = [ln.strip() for ln in sys.stdin.read().splitlines() if ln.strip()]
    if not files:
        die("changed paths not allowed: none")
    kind = branch_kind(branch)
    bad = []
    if kind == "finding":
        fnd = branch.rsplit("/", 1)[1]
        main = f"findings/{fnd}/finding.md"
        ev = re.compile(r"^findings/" + fnd + r"/evidence/[A-Za-z0-9][A-Za-z0-9._/-]*$")
        bad = [f for f in files if f != main and not (ev.match(f) and ".." not in f)]
        if main not in files:
            bad.append(f"(missing {main})")
    elif kind == "review":
        rev = branch.split("/")[1]
        ok = re.compile(r"^(findings/FND-[0-9]{6}/)?reviews/" + rev + r"\.md$")
        bad = [f for f in files if not ok.match(f)]
        if len(files) != 1:
            bad.append("(a review PR has exactly one file)")
    else:
        m = re.match(r"^TASK-[0-9]{6} ([a-z][a-z-]*): ", title)
        tkind = m.group(1) if m else ""
        if tkind == "graph-curation":
            ok = re.compile(r"^web/(digests/DIG|topics/TOP)-[A-Za-z0-9-]+\.md$")
        elif tkind in REVIEW_KINDS:
            ok = re.compile(r"^(findings/FND-[0-9]{6}/)?reviews/REV-[0-9]{6}\.md$")
        else:
            ok = re.compile(r"^(graveyard/GRV-[0-9]{6}\.md|reviews/REV-[0-9]{6}\.md)$")
        bad = [f for f in files if not ok.match(f)]
        if len(files) > 10:
            bad.append("(more than 10 files)")
    if bad:
        die("changed paths not allowed: " + " ".join(bad))


def count(results_dir):
    """Finding PRs opened today (UTC), from the result files."""
    today = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d")
    n = 0
    for name in os.listdir(results_dir) if os.path.isdir(results_dir) else []:
        if not name.endswith(".json"):
            continue
        try:
            with open(os.path.join(results_dir, name), encoding="utf-8") as f:
                r = json.load(f)
        except Exception:  # noqa: BLE001
            continue
        if r.get("status") == "opened" and "/FND-" in str(r.get("branch", "")) and str(r.get("at", "")).startswith(today):
            n += 1
    print(n)


def parse(path, expected_id):
    try:
        with open(path, encoding="utf-8") as f:
            e = json.load(f)
    except Exception as exc:  # noqa: BLE001
        die(f"invalid-json: {exc}")
    if not isinstance(e, dict):
        die("invalid-entry: not an object")
    branch = e.get("branch", "")
    title = e.get("title", "")
    body = e.get("body", "")
    if not isinstance(branch, str) or not BRANCH_RE.match(branch):
        die(f"bad-branch: {branch!r}")
    if entry_id(branch) != expected_id:
        die(f"id-mismatch: file {expected_id} vs branch {branch}")
    check_title(branch, title)
    if not isinstance(body, str) or not body.strip() or len(body) > MAX_BODY:
        die("bad-body")
    with open(os.environ["BODY_OUT"], "w", encoding="utf-8") as f:
        f.write(body)
    kind = branch_kind(branch)
    hold = check_gate(e.get("gate")) if kind == "finding" else ""
    rc = "1" if e.get("replace_closed") is True else "0"
    print(f"{branch}\t{title}\t{rc}\t{kind}\t{hold}")


def retitle(path, expected_id):
    """Entry {"branch", "title"} in retitle/<id>.json: rename the open PR of that branch."""
    try:
        with open(path, encoding="utf-8") as f:
            e = json.load(f)
    except Exception as exc:  # noqa: BLE001
        die(f"invalid-json: {exc}")
    branch, title = e.get("branch", ""), e.get("title", "")
    if not isinstance(branch, str) or not BRANCH_RE.match(branch):
        die(f"bad-branch: {branch!r}")
    if entry_id(branch) != expected_id:
        die(f"id-mismatch: file {expected_id} vs branch {branch}")
    check_title(branch, title)
    print(f"{branch}\t{title}")


def lint(path):
    with open(path, encoding="utf-8") as f:
        text = f.read()
    # Drop fenced blocks and inline code spans: links and handles inside code are allowed (protocol F5).
    stripped = re.sub(r"```.*?```", "", text, flags=re.S)
    stripped = re.sub(r"`[^`\n]*`", "", stripped)
    problems = []
    if re.search(r"(?<![\w.`/])@[A-Za-z0-9][A-Za-z0-9-]*", stripped):
        problems.append("bare @mention")
    if re.search(r"\b[A-Za-z0-9][\w.-]*/[\w.-]+#\d+\b", stripped):
        problems.append("owner/repo#n reference")
    for m in re.finditer(r"https?://github\.com/([\w.-]+)/[\w.-]+/(issues|pull)/\d+", stripped):
        if m.group(1).lower() != "shrincsnet":
            problems.append("clickable upstream issue/PR link")
            break
    for word in ("ghp_", "github_pat_", "BEGIN PRIVATE KEY"):
        if word in text:
            problems.append("looks like a secret")
            break
    if problems:
        die("body-lint: " + ", ".join(problems))


def result(out, rid, branch, status, pr, url, message):
    data = {
        "id": rid,
        "branch": branch,
        "status": status,
        "pr": int(pr) if pr.isdigit() else None,
        "url": url or None,
        "message": message,
        "at": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }
    with open(out, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=1)
        f.write("\n")


def pick(path, owner, repo_name=""):
    with open(path, encoding="utf-8") as f:
        prs = json.load(f)
    mine = [p for p in prs if (p.get("headRepositoryOwner") or {}).get("login", "").lower() == owner.lower()
            and (not repo_name or (p.get("headRepository") or {}).get("name", "").lower() == repo_name.lower())]
    mine.sort(key=lambda p: p.get("number", 0), reverse=True)
    for p in mine:
        print(p["number"], p["state"])


if __name__ == "__main__":
    cmd, args = sys.argv[1], sys.argv[2:]
    {"parse": parse, "retitle": retitle, "lint": lint, "result": result, "pick": pick, "paths": paths,
     "count": count}[cmd](*args)
