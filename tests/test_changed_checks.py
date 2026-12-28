"""Exercise scope selection and Git comparisons without a cluster."""
import subprocess
import tempfile
import unittest
from pathlib import Path

from scripts.ci.changed_checks import CHECKS, changed_paths, checks_for, select_checks
from unittest.mock import patch


class ChangedChecks(unittest.TestCase):
    def test_scopes(self):
        cases = [
            (["kubernetes/apps/homepage/base/deployment.yaml"], {"homepage_image", "checkov", "trivy", "kustomize", "yaml", "kubesec"}),
            (["kubernetes/apps/dex/base/deployment.yaml"], {"dex_image", "checkov", "trivy", "kustomize", "yaml", "kubesec"}),
            ([".github/workflows/app-image-security.yml"], {"homepage_image", "dex_image", "yaml"}),
            (["docs/guide.md"], set()),
            (["scripts/new_code.py"], {"bandit"}),
            (["infra/ansible/requirements.txt"], {"checkov", "ansible"}),
            (["infra/ansible/roles/example/tasks/main.yaml"], {"checkov", "ansible", "yaml"}),
            (["infra/terraform/main.tf"], {"checkov", "trivy"}),
            (["kubernetes/example/dashboard.json"], {"checkov", "trivy", "kustomize", "yaml", "kubesec"}),
            ([".github/workflows/python-sast.yml"], {"bandit", "yaml"}),
            (["scripts/ci/trivy-iac.sh", ".yamllint"], {"trivy", "yaml"}),
            (["scripts/ci/capture-check-report.sh"], set(CHECKS)),
        ]
        for paths, expected in cases:
            with self.subTest(paths=paths):
                self.assertEqual(checks_for(paths), expected)

    def test_manual_and_unavailable_diff_run_all(self):
        self.assertEqual(select_checks("workflow_dispatch", "", ""), set(CHECKS))
        self.assertEqual(select_checks("push", "0" * 40, "a" * 40), set(CHECKS))
        with patch("scripts.ci.changed_checks.subprocess.check_output", side_effect=OSError):
            self.assertEqual(select_checks("pull_request", "a" * 40, "b" * 40), set(CHECKS))

    def test_git_diff_includes_previous_name_and_deletions(self):
        with tempfile.TemporaryDirectory() as directory:
            repo = Path(directory)
            real_output = subprocess.check_output

            def git(*args):
                return real_output(["git", "-C", directory, *args]).decode().strip()

            def diff_in_fixture(command, **kwargs):
                return real_output(["git", "-C", directory, *command[1:]], **kwargs)

            def commit(message):
                git("add", "-A")
                git("-c", "user.email=ci@example.invalid", "-c", "user.name=CI",
                    "-c", "commit.gpgSign=false", "-c", "core.hooksPath=.git/no-hooks",
                    "commit", "-qm", message)
                return git("rev-parse", "HEAD")

            git("init", "-q")
            (repo / "infra/terraform").mkdir(parents=True)
            (repo / "infra/terraform/main.tf").write_text("fixture")
            (repo / "old script.py").write_text("fixture")
            base = commit("base")
            (repo / "old script.py").rename(repo / "renamed.md")
            (repo / "infra/terraform/main.tf").unlink()
            head = commit("head")
            with patch("scripts.ci.changed_checks.subprocess.check_output", side_effect=diff_in_fixture):
                for event in ("pull_request", "push"):
                    paths = changed_paths(event, base, head)
                    self.assertCountEqual(paths, ["old script.py", "renamed.md", "infra/terraform/main.tf"])
                    self.assertEqual(checks_for(paths), {"bandit", "checkov", "trivy"})


if __name__ == "__main__":
    unittest.main()
