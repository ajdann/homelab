"""Decide which CI jobs cover the changed paths of this event."""
import argparse
import os
import re
import subprocess
import sys

CHECKS = ("checkov", "trivy", "ansible", "bandit", "kustomize", "yaml", "kubesec", "homepage_image", "dex_image")
# Changes to the dispatcher or shared reporting affect every job.
SHARED_INPUTS = {
    ".github/workflows/security-checks.yml",
    "scripts/ci/changed_checks.py",
    "tests/test_changed_checks.py",
    "scripts/ci/capture-check-report.sh",
}


def checks_for(paths):
    selected = set()
    for path in paths:
        if path in SHARED_INPUTS or path == ".gitignore":
            return set(CHECKS)
        if path == ".github/workflows/app-image-security.yml":
            selected.update(("homepage_image", "dex_image"))
        if path == "kubernetes/apps/homepage/base/deployment.yaml":
            selected.add("homepage_image")
        if path == "kubernetes/apps/dex/base/deployment.yaml":
            selected.add("dex_image")
        kubernetes = path.startswith("kubernetes/")
        ansible = path.startswith("infra/ansible/")
        terraform = path.startswith("infra/terraform/")
        if kubernetes or terraform or ansible or path in {
            ".github/workflows/checkov.yml", "scripts/ci/checkov-iac.sh", ".checkov.yml",
            ".checkov.yaml",
        }:
            selected.add("checkov")
        if kubernetes or terraform or path in {
            ".github/workflows/trivy.yml", "scripts/ci/trivy-iac.sh",
            "trivy.yaml", ".trivyignore", ".trivyignore.yaml",
        }:
            selected.add("trivy")
        if ansible or path in {
            ".github/workflows/ansible-sca.yml", "scripts/ci/audit-ansible-deps.sh",
            "ansible.cfg", ".ansible.cfg",
        }:
            selected.add("ansible")
        if path.endswith(".py") or path in {".github/workflows/python-sast.yml", ".bandit"}:
            selected.add("bandit")
        if kubernetes or path == ".github/workflows/kustomize-validate.yml":
            selected.add("kustomize")
        if kubernetes or path.endswith((".yml", ".yaml", ".yamllint")) or path == ".yamllint":
            selected.add("yaml")
        if kubernetes or path == ".github/workflows/kubesec.yml":
            selected.add("kubesec")
    return selected


def changed_paths(event, base, head):
    if event not in {"pull_request", "push"}:
        raise ValueError("No comparison for this event")
    if any(not re.fullmatch(r"[0-9a-f]{40}", sha) or sha == "0" * 40 for sha in (base, head)):
        raise ValueError("Missing comparison commit")
    # Compare both names for a rename by representing it as a deletion and addition.
    revision_range = base + ("..." if event == "pull_request" else "..") + head
    diff = subprocess.check_output(
        ["git", "diff", "--name-only", "--no-renames", "-z", revision_range, "--"],
        stderr=subprocess.PIPE,
    )
    return [os.fsdecode(path) for path in diff.split(b"\0") if path]


def select_checks(event, base, head):
    if event == "workflow_dispatch":
        return set(CHECKS)
    try:
        return checks_for(changed_paths(event, base, head))
    except (OSError, ValueError, subprocess.CalledProcessError):
        print("Changed paths unavailable. Running every check.", file=sys.stderr)
        return set(CHECKS)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("event")
    parser.add_argument("base")
    parser.add_argument("head")
    args = parser.parse_args()
    selected = select_checks(args.event, args.base, args.head)
    for check in CHECKS:
        print(f"{check}={str(check in selected).lower()}")


if __name__ == "__main__":
    main()
