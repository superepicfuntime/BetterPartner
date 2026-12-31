#!/usr/bin/env python3
"""Check GitLab upstream and report changes in a single GitHub issue."""

import argparse
from dataclasses import dataclass
import json
import os
from pathlib import Path
import re
import subprocess


UPSTREAM = "https://gitlab.com/silvereyes/better-partner.git"
PROJECT = "https://gitlab.com/silvereyes/better-partner"
TITLE = "Upstream changes available from GitLab"
MARKER = re.compile(r"<!-- better-partner-upstream:([0-9a-f]{40}) -->")


@dataclass
class Status:
    state: str
    sha: str
    base: str = ""
    count: int = 0


def command(args, root):
    result = subprocess.run(args, cwd=root, capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or f"{args[0]} exited with {result.returncode}")
    return result.stdout.strip()


def git(root, *args, allowed=(0,)):
    result = subprocess.run(["git", *args], cwd=root, capture_output=True, text=True)
    if result.returncode not in allowed:
        raise RuntimeError(result.stderr.strip() or f"git {args[0]} exited with {result.returncode}")
    return result


def upstream_status(root):
    git(root, "fetch", "--no-tags", UPSTREAM, "main")
    sha = git(root, "rev-parse", "FETCH_HEAD").stdout.strip()
    if not re.fullmatch(r"[0-9a-f]{40}", sha):
        raise RuntimeError("GitLab returned an invalid commit ID")
    if git(root, "merge-base", "--is-ancestor", sha, "HEAD", allowed=(0, 1)).returncode == 0:
        return Status("synced", sha)
    base = git(root, "merge-base", "HEAD", sha, allowed=(0, 1))
    count = int(git(root, "rev-list", "--count", f"HEAD..{sha}").stdout.strip())
    if base.returncode == 1:
        return Status("diverged", sha, count=count)
    if git(root, "merge-base", "--is-ancestor", "HEAD", sha, allowed=(0, 1)).returncode == 0:
        return Status("ahead", sha, base.stdout.strip(), count)
    return Status("diverged", sha, base.stdout.strip(), count)


def issue_marker(issue):
    match = MARKER.search(issue.get("body") or "")
    return match.group(1) if match else ""


def issue_body(status):
    lines = [
        f"GitLab upstream `main` is at [`{status.sha[:12]}`]({PROJECT}/-/commit/{status.sha}).",
        f"GitHub `main` is missing **{status.count}** upstream commit(s).",
    ]
    if status.state == "diverged":
        lines.append("The histories have diverged or no longer share a commit; review manually before merging.")
    if status.base:
        lines.append(f"[Compare upstream changes]({PROJECT}/-/compare/{status.base}...{status.sha})")
    lines.extend([
        "",
        "Review and merge on a branch; this workflow never merges automatically:",
        "",
        "```sh",
        f"git remote add upstream {UPSTREAM}  # only if not already configured",
        "git fetch upstream main",
        "git switch -c sync/upstream",
        "git merge upstream/main",
        "```",
        "",
        "Keep the commented source and generated runtime aligned, and run the focused tests.",
        "Closing this issue suppresses reminders for this exact upstream commit; a later commit opens it again.",
        "",
        f"<!-- better-partner-upstream:{status.sha} -->",
    ])
    return "\n".join(lines)


def sync_issue(status, repo, root):
    def gh(*args):
        if args[0] == "api":
            return command(["gh", *args], root)
        return command(["gh", *args, "--repo", repo], root)

    data = json.loads(gh("api", "--paginate", "--slurp", f"repos/{repo}/issues?state=all&per_page=100"))
    matches = [issue for page in data for issue in page if issue["title"] == TITLE and "pull_request" not in issue]
    matches.sort(key=lambda issue: (issue["state"].upper() == "OPEN", issue["number"]), reverse=True)
    issue = matches[0] if matches else None
    if status.state == "synced":
        if issue and issue["state"].upper() == "OPEN":
            gh("issue", "close", str(issue["number"]), "--comment",
               f"GitHub `main` now includes upstream commit `{status.sha}`. Closing this reminder.")
            return "closed upstream reminder"
        return "upstream is synchronized; no issue needed"
    if issue and issue_marker(issue) == status.sha:
        return "reminder already matches this upstream commit"
    body = issue_body(status)
    if not issue:
        gh("issue", "create", "--title", TITLE, "--body", body)
        return "created upstream reminder"
    gh("issue", "edit", str(issue["number"]), "--body", body)
    if issue["state"].upper() == "OPEN":
        gh("issue", "comment", str(issue["number"]), "--body",
           f"GitLab `main` advanced to `{status.sha}`; the reminder has been updated.")
    else:
        gh("issue", "reopen", str(issue["number"]), "--comment",
           f"GitLab `main` advanced to `{status.sha}`; the reminder has been updated.")
    return "updated upstream reminder"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", default=os.environ.get("GITHUB_REPOSITORY"))
    parser.add_argument("--dry-run", action="store_true", help="fetch and report without touching GitHub issues")
    args = parser.parse_args()
    if not args.dry_run and not args.repo:
        parser.error("--repo or GITHUB_REPOSITORY is required unless --dry-run is set")
    try:
        root = Path(__file__).resolve().parent.parent
        status = upstream_status(root)
        print(f"{status.state}: {status.sha}")
        if not args.dry_run:
            print(sync_issue(status, args.repo, root))
    except (RuntimeError, ValueError) as error:
        parser.exit(1, f"error: {error}\n")


if __name__ == "__main__":
    main()
