"""Start or publish a homelab agent branch. Never merge or deploy."""
import argparse
import json
import re
import subprocess
import time
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REPO = "ajdann/homelab"


def run(*args):
    return subprocess.run(args, cwd=ROOT, encoding="utf-8", check=True,
                          stdout=subprocess.PIPE).stdout.strip()


def validate_branch(branch):
    if not re.fullmatch(r"(feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)/[a-z0-9]+(?:-[a-z0-9]+)*", branch):
        raise SystemExit("Use a Conventional Commit type and a lowercase slug, such as ci/pr-check-reports.")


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
        url = run("gh", "pr", "create", "--repo", REPO, "--draft", "--base", "dev",
                  "--head", branch, "--title", run("git", "log", "-1", "--format=%s", head),
                  "--body-file", str(body.resolve()))
    elif len(prs) == 1 and prs[0]["headRefOid"] == head:
        url = prs[0]["url"]
    else:
        raise SystemExit("PR head differs from published commit. Refresh before review.")
    print(url)
    print("Review head", head)
    return int(url.rsplit("/", 1)[-1])


def api(path, *args):
    return json.loads(run("gh", "api", f"repos/{REPO}/{path}", *args))


def issue_metadata(number):
    issue = api(f"issues/{number}")
    if "pull_request" in issue or issue["state"] != "open":
        raise SystemExit("Select an open issue in this repository.")
    milestone = issue.get("milestone")
    if not milestone or milestone["state"] != "open":
        raise SystemExit("Set an open milestone on the issue before publishing.")
    labels = {label["name"] for label in issue["labels"]}
    kind = labels & {"bug", "enhancement", "documentation"}
    if not kind:
        raise SystemExit("Give the issue a bug, enhancement or documentation label.")
    return milestone["number"], sorted(kind | {"codex"})


def attach_project(project_number, pr_id):
    query = """query($owner:String!, $number:Int!) {
      user(login:$owner) { projectV2(number:$number) { id closed } }
    }"""
    project = json.loads(run("gh", "api", "graphql", "-f", f"query={query}",
                             "-f", f"owner={REPO.split('/')[0]}", "-F",
                             f"number={project_number}"))["data"]["user"]["projectV2"]
    if not project or project["closed"]:
        raise SystemExit("Select an open GitHub Project owned by the repository owner.")
    mutation = """mutation($project:ID!, $content:ID!) {
      addProjectV2ItemById(input:{projectId:$project,contentId:$content}) {
        item { id }
      }
    }"""
    run("gh", "api", "graphql", "-f", f"query={mutation}", "-f",
        f"project={project['id']}", "-f", f"content={pr_id}")


def apply_metadata(number, issue_number, milestone, labels, assignee, project):
    path = f"issues/{number}"
    pr = api(path)
    body = pr.get("body") or ""
    reference = f"Tracks #{issue_number} <!-- agent-pr:issue -->"
    existing = [line for line in body.splitlines() if "<!-- agent-pr:issue -->" in line]
    if existing and existing != [reference]:
        raise SystemExit("PR already references a different issue. Check it before reassigning.")
    if not existing:
        body = f"{body.rstrip()}\n\n{reference}\n".lstrip()
    with tempfile.TemporaryDirectory() as directory:
        payload = Path(directory) / "metadata.json"
        payload.write_text(json.dumps({"body": body, "milestone": milestone}), encoding="utf8")
        api(path, "--method", "PATCH", "--input", str(payload))
    assigned = api(f"{path}/assignees", "--method", "POST", "-f", f"assignees[]={assignee}")
    if assignee not in {user["login"] for user in assigned["assignees"]}:
        raise SystemExit(f"GitHub did not assign {assignee}. Check repository access.")
    api(f"{path}/labels", "--method", "POST", *(arg for label in labels
                                                 for arg in ("-f", f"labels[]={label}")))
    print(f"Development: link issue #{issue_number} in the GitHub PR sidebar.")
    if project is None:
        raise SystemExit("PR published. Project pending. Rerun submit with --project NUMBER.")
    attach_project(project, pr["node_id"])



def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    commands.add_parser("start").add_argument("branch")
    submit = commands.add_parser("submit")
    submit.add_argument("body", type=Path)
    submit.add_argument("--issue", type=int, required=True)
    submit.add_argument("--assignee", default="ajdann")
    submit.add_argument("--project", type=int, help="GitHub Project number (repository owner)")
    args = parser.parse_args()
    branch = args.branch if args.action == "start" else run("git", "branch", "--show-current")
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
        milestone, labels = issue_metadata(args.issue)
        number = publish(branch, args.body)
        apply_metadata(number, args.issue, milestone, labels, args.assignee, args.project)


if __name__ == "__main__":
    main()
