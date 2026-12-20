"""Offline checks for publication boundaries. No GitHub or VM calls."""
import unittest
from unittest.mock import patch
from pathlib import Path

from scripts import agent_pr


class PublicationTests(unittest.TestCase):
    def test_protected_and_invalid_branches(self):
        for branch in ("main", "dev", "", "agent/../dev", "agent/evil:dev"):
            with self.subTest(branch=branch), self.assertRaises(SystemExit):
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
                        return '[{"headRefOid":"' + sha + '","isCrossRepository":false,"url":"example"}]'
                    return ""

                run.side_effect = simulate
                if mode in ("dirty", "stale"):
                    with self.assertRaises(SystemExit):
                        agent_pr.publish("agent/example", Path(__file__))
                else:
                    agent_pr.publish("agent/example", Path(__file__))
                calls = [call.args for call in run.call_args_list]
                pushes = [cmd for cmd in calls if cmd[1] == "push"]
                self.assertEqual(pushes, [] if mode == "dirty" else [
                    ("git", "push", "origin", "a" * 40 + ":refs/heads/agent/example")])
                creations = [cmd for cmd in calls if cmd[1:3] == ("pr", "create")]
                self.assertEqual(len(creations), int(mode == "new"))
                for cmd in creations:
                    self.assertIn("--draft", cmd)
                    self.assertEqual(cmd[cmd.index("--base") + 1], "dev")
