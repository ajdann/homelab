# Agent-assisted changes

Ask Codex to “Use $agent-pr to implement <change>, open a draft PR and delegate an independent $security-review.” One agent edits. A separate reviewer returns policy evidence to the parent. The owner decides when to mark ready and merge.

```mermaid
flowchart LR
    A[origin/dev] --> B[ci/topic]
    B --> C[Draft PR to dev]
    C --> D[GitHub checks]
    D --> E[Read-only review]
    E -->|Fix and retest| B
    E -->|Accepted by owner| F[Human merge]
    F --> G[Flux tracks dev]
```

Python 3.9+, Git and authenticated GitHub CLI are required. Run these commands from the checkout with the workflow installed.

```sh
python scripts/agent_pr.py start docs/health-checks
# Make the change, test, review and commit selected paths.
python scripts/agent_pr.py submit /path/to/pr-body.md --issue "$ISSUE_NUMBER" --project "$PROJECT_NUMBER"
```

Use a Conventional Commit type for the branch prefix, followed by a lowercase slug. For example, use `ci/pr-check-reports` for the branch and `ci: report security checks on PRs` for the commit.

The helper publishes committed changes and creates or reuses a draft targeting dev. Codex coordinates review in the active session. A plain git push does not run a model. GitHub Actions provide CI evidence. The local agent has no authority to approve a PR. For an updated PR repeat submit and review against the new head.

The skill follows [the decision policy](../.agents/skills/security-review/references/policy.md). Example: a pending Gitleaks run means INCOMPLETE even if Checkov succeeded. A new commit makes the previous report stale. A policy violation takes precedence over missing evidence. Use offline fixtures to test decisions without a cluster.

## PR metadata

Start with a real open issue in this repository. Give it a bug, enhancement or documentation label and an open milestone. Submit assigns the PR to ajdann by default (override with --assignee), adds the issue's type labels and codex, and copies the milestone. Pass the owner's GitHub Project number as --project. The GitHub CLI credential needs the project scope. If Project attachment fails, rerun submit after restoring access. It reuses the existing PR and preserves other labels and assignees.

The helper adds a Tracks reference to the PR body. For dev, open the PR's Development sidebar and select the same issue before marking the draft ready. GitHub's closing keywords only create automatic links for PRs into the default branch. The reference in the description is useful for navigation while the sidebar link is pending.

## Repository settings

For server enforcement, require pull requests on dev, disallow force pushes and select required checks that run on every PR. Keep path-filtered checks conditional. For a solo repo, requiring another human approval needs an eligible second reviewer. Verify the ruleset before depending on enforcement. Promote stable snapshots separately via dev to main. Roll back a merged change via a reviewed revert PR to dev.
