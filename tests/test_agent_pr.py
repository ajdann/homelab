"""Offline checks for publication boundaries. No GitHub or VM calls."""
import unittest
from unittest.mock import patch
from pathlib import Path

from scripts import agent_pr


class PublicationTests(unittest.TestCase):
    def test_protected_and_invalid_branches(self):
        for branch in ("main", "dev", "", "agent/example", "ci/../dev", "fix:example", "fix/evil:dev", "ci/two--hyphens"):
            with self.subTest(branch=branch), self.assertRaises(SystemExit):
                agent_pr.validate_branch(branch)

    def test_typed_branch_names(self):
        for branch in ("ci/pr-check-reports", "fix/k3s-config", "docs/health-checks"):
            with self.subTest(branch=branch):
                agent_pr.validate_branch(branch)

    @patch("scripts.agent_pr.time.sleep")
    def test_publish(self, sleep):
        for mode in ("new", "existing", "dirty", "stale", "delayed"):
            with self.subTest(mode=mode), patch.object(agent_pr, "run") as run:
                sleep.reset_mock()

                def simulate(*args):
                    if args[1] == "rev-parse":
                        return "a" * 40
                    if args[1] == "status" and mode == "dirty":
                        return " M tracked.txt"
                    if args[1] == "diff":
                        return "docs/change.md"
                    if args[1:3] == ("pr", "list"):
                        if mode == "new":
                            return "[]"
                        stale = mode == "stale" or (mode == "delayed" and not sleep.called)
                        sha = ("b" if stale else "a") * 40
                        return '[{"headRefOid":"' + sha + '","isCrossRepository":false,"url":"https://github.com/ajdann/homelab/pull/12"}]'
                    if args[1:3] == ("pr", "create"):
                        return "https://github.com/ajdann/homelab/pull/12"
                    return ""

                run.side_effect = simulate
                if mode in ("dirty", "stale"):
                    with self.assertRaises(SystemExit):
                        agent_pr.publish("ci/example", Path(__file__))
                else:
                    agent_pr.publish("ci/example", Path(__file__))
                calls = [call.args for call in run.call_args_list]
                pushes = [cmd for cmd in calls if cmd[1] == "push"]
                self.assertEqual(pushes, [] if mode == "dirty" else [
                    ("git", "push", "origin", "a" * 40 + ":refs/heads/ci/example")])
                creations = [cmd for cmd in calls if cmd[1:3] == ("pr", "create")]
                self.assertEqual(len(creations), int(mode == "new"))
                for cmd in creations:
                    self.assertIn("--draft", cmd)
                    self.assertEqual(cmd[cmd.index("--base") + 1], "dev")

    @patch.object(agent_pr, "api")
    def test_issue_metadata(self, api):
        issue = {"state": "open", "milestone": {"state": "open", "number": 3},
                 "labels": [{"name": "bug"}, {"name": "help wanted"}]}
        api.return_value = issue
        self.assertEqual(agent_pr.issue_metadata(46), (3, ["bug", "codex"]))
        for override in ({"state": "closed"}, {"milestone": None}, {"labels": []},
                         {"pull_request": {}}):
            api.return_value = dict(issue, **override)
            with self.subTest(override=override), self.assertRaises(SystemExit):
                agent_pr.issue_metadata(46)

    @patch.object(agent_pr, "attach_project")
    @patch.object(agent_pr, "api")
    def test_metadata_preserves_pr_body_and_links_project(self, api, project):
        def call(path, *args):
            if not args:
                return {"body": "## Change\nExisting description", "node_id": "PR1"}
            if path == "issues/12":
                import json
                data = json.loads(Path(args[-1]).read_text(encoding="utf8"))
                self.assertEqual(data["body"], "## Change\nExisting description\n\n"
                                               "Tracks #46 <!-- agent-pr:issue -->\n")
                self.assertEqual(data["milestone"], 3)
            if path.endswith("/assignees"):
                return {"assignees": [{"login": "ajdann"}]}
            return {}

        api.side_effect = call
        agent_pr.apply_metadata(12, 46, 3, ["bug", "codex"], "ajdann", 2)
        project.assert_called_once_with(2, "PR1")
