#!/usr/bin/env python3
"""Helpers for pr_queue_runner.sh. Pure text checks only: never executes branch content.

Usage:
  pr_queue_lib.py parse  <entry.json> <expected_id>      -> prints branch\\ttitle\\treplace_closed, writes body to $BODY_OUT
  pr_queue_lib.py retitle <entry.json> <expected_id>    -> prints branch\ttitle for a PR rename
  pr_queue_lib.py lint   <body_file>                     -> exit 1 with reason if the PR body breaks protocol F5
  pr_queue_lib.py result <out.json> <id> <branch> <status> <pr> <url> <message>
  pr_queue_lib.py pick   <gh_pr_list_json> <fork_owner> [repo] -> prints "<number> <state>" of this owner's PRs, newest first
"""
import json, os, re, sys, datetime

BRANCH_RE = re.compile(r"^(t/TASK-[0-9]{6}/[0-9]+|r/REV-[0-9]{6})$")
MAX_TITLE = 256
MAX_BODY = 60000


def die(msg):
    print(msg, file=sys.stderr)
    sys.exit(1)


def entry_id(branch):
    return branch.replace("/", "__")


def check_title(branch, title):
    if not isinstance(title, str) or not title.strip() or len(title) > MAX_TITLE or "\n" in title:
        die("bad-title")
    # Protocol 6.4 PR titles (the gate fails "naming" otherwise).
    if branch.startswith("t/"):
        task = branch.split("/")[1]
        m = re.match(r"^(TASK-[0-9]{6}) ([a-z][a-z-]*): (.+)$", title)
        if not m or m.group(1) != task:
            die(f'bad-title: must be "{task} <kind>: <summary>"')
        if len(m.group(3)) > 70:
            die(f"bad-title: summary is {len(m.group(3))} chars, max 70")
    else:
        rev = branch.split("/")[1]
        if not re.match(r"^" + re.escape(rev) + r" review of [A-Z]{3}-[0-9]{6}: \S", title):
            die(f'bad-title: must be "{rev} review of <subject-id>: <verdict>"')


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
    rc = "1" if e.get("replace_closed") is True else "0"
    print(f"{branch}\t{title}\t{rc}")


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
    {"parse": parse, "retitle": retitle, "lint": lint, "result": result, "pick": pick}[cmd](*args)
