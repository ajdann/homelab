import json
import unittest
from unittest.mock import patch

from scripts import ai_review as ai


PR = {"number": 2, "head": {"sha": "a" * 40}, "base": {"sha": "b" * 40, "ref": "dev"},
      "state": "open", "changed_files": 1}
FILE = {"filename": "app.py", "patch": "+return 1"}


class ReviewTests(unittest.TestCase):
    def test_exact_serialized_limit(self):
        size = len(json.dumps([FILE, FILE]))
        with patch.object(ai, "LIMIT", size):
            self.assertEqual(ai.select([FILE, FILE]), [FILE, FILE])
        with patch.object(ai, "LIMIT", size - 1):
            self.assertEqual(ai.select([FILE, FILE]), [FILE])

    @patch.object(ai, "github")
    def test_pagination(self, gh):
        gh.side_effect = [[FILE] * 100, [FILE]]
        self.assertEqual(len(list(ai.pages("pulls/2/files"))), 101)
        gh.assert_called_with("pulls/2/files?per_page=100&page=2")

    @patch.object(ai, "review")
    @patch.object(ai, "github")
    def test_changed_base_before_model(self, gh, model):
        gh.side_effect = [PR, [FILE], dict(PR, base={"sha": "d" * 40, "ref": "dev"})]
        ai.run(PR, "rules")
        model.assert_not_called()

    def test_filter(self):
        excluded = [{"filename": name, "patch": "data"} for name in
                    (".env.yaml", "secrets/log.md", "db.secret.enc.yaml", "bundle.bin")]
        excluded += [dict(FILE, previous_filename="secret.yaml"),
                     dict(FILE, patch="+password: example"), dict(FILE, patch="x" * ai.LIMIT),
                     {"filename": "binary.py"}]
        self.assertEqual(ai.select(excluded + [FILE]), [FILE])

    @patch.object(ai, "request")
    def test_response_and_limit(self, api):
        api.return_value = {"status": "completed", "output": [{"type": "reasoning"},
            {"content": [{"type": "output_text", "text": "OK"}]}]}
        with patch.dict(ai.os.environ, OPENAI_API_KEY="fake", AI_REVIEW_MODEL="test"):
            self.assertEqual(ai.review([FILE], "rules"), "OK")
            self.assertFalse(api.call_args.args[3]["store"])
            self.assertNotIn("tools", api.call_args.args[3])
            api.return_value = {"status": "incomplete"}
            with self.assertRaises(SystemExit):
                ai.review([FILE], "rules")

    @patch.object(ai, "review", return_value="Looks good")
    @patch.object(ai, "github")
    def test_new_head_during_review(self, gh, model):
        gh.side_effect = [PR, [FILE], PR, dict(PR, head={"sha": "c" * 40})]
        ai.run(PR, "rules")
        model.assert_called_once()
        self.assertEqual(gh.call_count, 4)

    @patch.object(ai, "review", return_value="```\n@someone")
    @patch.object(ai, "github")
    def test_update_only_own_comment(self, gh, model):
        fake = {"id": 1, "user": {"login": "another-user"}, "body": ai.MARKER}
        bot = dict(fake, id=2, user={"login": "github-actions[bot]"})
        for comments, endpoint, method in [([fake], "issues/2/comments", "POST"),
                                            ([fake, bot], "issues/comments/2", "PATCH")]:
            gh.side_effect = [PR, [FILE], PR, PR, comments, {}]
            ai.run(PR, "rules")
            path, verb, data = gh.call_args.args
            self.assertEqual((path, verb), (endpoint, method))
            self.assertIn(PR["head"]["sha"], data["body"])
            self.assertNotIn("@someone", data["body"])
            self.assertEqual(data["body"].count("```"), 2)

    @patch.object(ai, "review")
    @patch.object(ai, "github")
    def test_no_model_for_excluded_files(self, gh, model):
        gh.side_effect = [PR, [{"filename": "private.key"}], PR, PR, [], {}]
        ai.run(PR, "rules")
        model.assert_not_called()
        self.assertIn("0/1", gh.call_args.args[2]["body"])
