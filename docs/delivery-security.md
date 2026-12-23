# Delivery security

The Python SAST job runs Bandit on tracked Python files when a pull request to dev or main, or a push to either branch, changes Python files or the Bandit setup. A high-severity, high-confidence finding fails the job. Tool failures and reported file parsing errors also fail it. The Actions log identifies the file, line and rule. Review the code at that revision, fix the cause and rerun the check. Explain any narrowly scoped suppression at its call site and in the PR. A successful scan covers only Bandit's enabled rules at this threshold.

[IaC checks and coverage](iac-scanning.md) · [Ansible Python dependencies](ansible-dependencies.md)

## Maintaining the evidence

| When the change affects | Where to record it | What the reader needs |
| --- | --- | --- |
| A trust boundary, persistent storage or a significant architecture trade-off | A dated ADR under docs/decisions | Context, options considered, decision, consequences and an issue or PR link. Mark superseded decisions. |
| A security control | The relevant security or platform document | Threat, scope, enforcement mode, exception owner and expiry, validation and revision. |
| Alert handling or recovery | A runbook under docs/runbooks | Trigger, expected signal, triage, mitigation, rollback and a recovery check. Record the date of the last exercise. |
| Reliability of a demonstrated service | docs/observability.md and the service runbook | User-visible indicator, measurement window, target, alert action and observed result. Record recovery time and data loss after a restore drill. |

Use the issue and project board for ownership and status. Link the implementation PR to sanitized CI evidence. Record a runtime result after a real exercise and identify the deployed revision. Use Obsidian for planning and private operational context.

## CI scope

Security checks compares the PR base and head using their merge base. Pushes compare the previous and new branch tips. A manual run checks all applicable inputs. If Git cannot compare revisions, all eligible checks run. The diff includes deletions and both sides of renames.

- Bandit scans tracked Python files when Python or the Bandit setup changes.
- Checkov covers Terraform, Kubernetes and Ansible. Trivy covers Terraform and the rendered Kubernetes manifests.
- Ansible SCA also validates playbook syntax, so changes anywhere under infra/ansible run the job.
- Kustomize and Kubesec run on Kubernetes changes. YAML Lint also runs on YAML or lint settings changes.

The PR table lists jobs outside the change scope as Skipped. Use the Security checks workflow for a full manual run. Gitleaks still runs independently on every PR.

The Security checks gate reports one stable result for branch protection. An irrelevant job can be skipped. Routing errors and unsuccessful applicable jobs fail the gate.
