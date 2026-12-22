---
name: agent-pr
description: Deliver a homelab code change through a feature branch, GitHub draft PR and independent policy review. Use for implementation through PR or updating a submitted change. Skip local-only tasks, planning and standalone reviews.
---

# Deliver a change

1. Inspect git status, preserving unrelated work. From the repo root run `python scripts/agent_pr.py start <type>/<slug>` with Python 3.9+ for new work. Resume an existing task branch only after confirming its scope. Use one writer. Identify the real issue and confirm its type label and milestone. Define acceptance criteria and rollback before editing.
2. Validate locally. Stage only intended paths. Review the staged diff, commit and inspect the complete origin/dev...HEAD diff. Keep private notes, secrets and raw logs out of Git. Stop before publication if the request is local only.
3. Prepare a temporary UTF-8 Markdown PR body with outcome, validation, pending checks and rollback. Run `python scripts/agent_pr.py submit <body-file> --issue <number> --project <number>`. Repeating submit pushes new commits and reuses the open PR. Edit its description if scope changed. Confirm assignee, labels, milestone and Project. Link the issue in the Development sidebar and report any missing metadata. If dev advanced, integrate it explicitly and retest. Never force push.
4. Read base.sha, head.sha and head.repo.full_name via `gh api repos/ajdann/homelab/pulls/<number>`. Use `gh pr view <number> --json headRefOid,statusCheckRollup` for checks. Confirm the PR targets dev in this repo and matches local HEAD. Collect applicable checks and their links. Give the same pinned diff and evidence to a separate read-only policy_reviewer using $security-review. Pass trusted instructions from the base. For first installation supply the reviewed skill explicitly. If delegation is unavailable report independent review pending.
5. Review correctness, tests and rollback separately. Resolve actionable findings on the same branch, rerun affected checks and repeat review for each new revision. Stop if the same issue persists after two fixes. Verify both SHAs still match before delivering the report. Return the PR link, decision, evidence and outstanding human decisions. Keep the PR draft for the owner. Never merge, promote, approve or deploy.
