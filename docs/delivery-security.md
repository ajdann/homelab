# Delivery security

The Python SAST job runs Bandit on tracked Python files when a pull request to dev or main, or a push to either branch, changes Python files or the Bandit setup. A high-severity, high-confidence finding fails the job. Tool failures and reported file parsing errors also fail it. The Actions log identifies the file, line and rule. Review the code at that revision, fix the cause and rerun the check. Explain any narrowly scoped suppression at its call site and in the PR. A successful scan covers only Bandit's enabled rules at this threshold.

[IaC checks and coverage](iac-scanning.md) · [Ansible Python dependencies](ansible-dependencies.md)

## Documentation review

Before editing, identify who will use the change and which existing page they
would open. Update that page in the same PR. If the reader's actions and the
design stay the same, skip the documentation change.

| What changes? | What to update |
| --- | --- |
| Installation, access or a default | Update the component README or setup guide. Link to the configuration for values that change often. |
| Traffic, dependencies or storage | Trace the changed path in the platform guide or diagram. Show the boundary, direction, optional components and failure impact. |
| A security control | Explain the threat, scope, audit or enforcement mode and how to verify it. Link exceptions to an owner and expiry. |
| A significant choice about trust, persistence or failure isolation | Record one decision in `docs/decisions/NNNN-title.md`. Include date, status, constraint, realistic alternative, trade-off and issue or PR. Preserve accepted reasoning. Link a superseding ADR in both directions if the choice changes. |
| An alert or a recovery action | Extend the [SRE runbook](runbooks/telemetry.md) for that symptom or the relevant service procedure. Give the signal, user impact, first diagnostic, safe action, rollback and recovery check. For an SLO include the indicator, window and target. |
| A suspected compromise | Update [incident response](runbooks/incident-response.md). Include how to scope the event, preserve evidence, contain it safely, recover and check for recurrence. |

Create a runbook only when a distinct failure requires a human decision. Link it
from the alert or service page. Index new guides and ADRs in [Documentation](README.md).
Keep setup steps in one place. Avoid repeating manifests, PR histories and generic advice.

Check links and compare changed claims with source files. Mark untested procedures
as such. After an exercise, record the date, environment, revision and sanitized
result in the issue. Link it from the procedure and correct any steps that failed.
For restores include recovery time and data loss. Keep raw logs and private planning
out of Git.

Adapted from [Diataxis](https://diataxis.fr/), [AWS ADR guidance](https://docs.aws.amazon.com/prescriptive-guidance/latest/architectural-decision-records/adr-process.html),
[Google SRE on-call guidance](https://sre.google/workbook/on-call/) and
[NIST incident response guidance](https://csrc.nist.gov/pubs/sp/800/61/r3/final).

## CI scope

Security checks compares the PR base and head using their merge base. Pushes compare the previous and new branch tips. A manual run checks all applicable inputs. If Git cannot compare revisions, all eligible checks run. The diff includes deletions and both sides of renames.

- Bandit scans tracked Python files when Python or the Bandit setup changes.
- Checkov covers Terraform, Kubernetes and Ansible. Trivy covers Terraform and the rendered Kubernetes manifests.
- Ansible SCA also validates playbook syntax, so changes anywhere under infra/ansible run the job.
- Kustomize and Kubesec run on Kubernetes changes. YAML Lint also runs on YAML or lint settings changes.
- Homepage and Dex have separate image checks in the PR table. Each runs
  when its base Deployment changes. Editing the shared scanner or running
  checks manually scans both. Each check resolves the Linux amd64 digest from
  the declared tag and uses that digest for the advisory vulnerability report
  and CycloneDX SBOM. Registry, scanner and artifact errors fail the check.
  This covers the two base Deployment images. Helm workloads and live image
  IDs are outside this coverage.

The PR table lists jobs outside the change scope as Skipped. Use the Security checks workflow for a full manual run. Gitleaks still runs independently on every PR.

The Security checks gate reports one stable result for branch protection. An irrelevant job can be skipped. Routing errors and unsuccessful applicable jobs fail the gate.
