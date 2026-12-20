"""Start or publish a homelab agent branch. Never merge or deploy."""
import argparse
import json
import re
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REPO = "ajdann/homelab"


def run(*args):
    return subprocess.run(args, cwd=ROOT, text=True, check=True,
                          stdout=subprocess.PIPE).stdout.strip()


def validate_branch(branch):
    if not re.fullmatch(r"agent/[a-z0-9][a-z0-9-]*", branch):
        raise SystemExit("Use agent/<lowercase-slug>.")


def publish(branch, body):
    head = run("git", "rev-parse", "HEAD")
    if run("git", "status", "--porcelain", "--untracked-files=no"):
        raise SystemExit("Commit or isolate tracked edits before publishing.")
    if not body.is_file() or not body.read_text(encoding="utf-8").strip():
        raise SystemExit("Provide a non-empty PR description.")
    run("git", "merge-base", "--is-ancestor", "origin/dev", head)
    if not run("git", "diff", "--name-only", "origin/dev..."+head):
        raise SystemExit("No changes relative to dev.")
    run("git", "push", "origin", f"{head}:refs/heads/{branch}")
    query = ("gh", "pr", "list", "--repo", REPO, "--base", "dev", "--head",
             branch, "--state", "open", "--json", "url,headRefOid,isCrossRepository")
    prs = [pr for pr in json.loads(run(*query)) if not pr["isCrossRepository"]]
    if len(prs) == 1:
        for delay in (1, 2, 4):
            if prs[0]["headRefOid"] == head:
                break
            time.sleep(delay)
            prs = [pr for pr in json.loads(run(*query)) if not pr["isCrossRepository"]]
            if len(prs) != 1:
                raise SystemExit("PR changed during refresh. Verify before retrying.")
    if not prs:
        print(run("gh", "pr", "create", "--repo", REPO, "--draft", "--base", "dev",
                  "--head", branch, "--title", run("git", "log", "-1", "--format=%s", head),
                  "--body-file", str(body.resolve())))
    elif len(prs) == 1 and prs[0]["headRefOid"] == head:
        print(prs[0]["url"])
    else:
        raise SystemExit("PR head differs from published commit. Refresh before review.")
    print("Review head", head)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    commands.add_parser("start").add_argument("slug")
    commands.add_parser("submit").add_argument("body", type=Path)
    args = parser.parse_args()
    branch = ("agent/" + args.slug if args.action == "start"
              else run("git", "branch", "--show-current"))
    validate_branch(branch)
    for flag in ([], ["--push"]):
        url = run("git", "remote", "get-url", *flag, "--all", "origin").removesuffix(".git")
        if url not in ("git@github.com:" + REPO, "https://github.com/" + REPO):
            raise SystemExit("Expected ajdann/homelab as the only origin.")
    run("git", "fetch", "origin", "refs/heads/dev:refs/remotes/origin/dev")
    if args.action == "start":
        if run("git", "status", "--porcelain", "--untracked-files=no"):
            raise SystemExit("Isolate existing edits before starting a new task.")
        run("git", "switch", "--no-track", "-c", branch, "origin/dev")
    else:
        publish(branch, args.body)


if __name__ == "__main__":
    main()
