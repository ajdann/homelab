# Agent-assisted changes

Ask Codex to “Use $agent-pr to implement <change>, open a draft PR and delegate an independent $security-review.” One agent edits. A separate reviewer returns policy evidence to the parent. The owner decides when to mark ready and merge.

```mermaid
flowchart LR
    A[origin/dev] --> B[agent/topic]
    B --> C[Draft PR to dev]
    C --> D[GitHub checks]
    D --> E[Read-only review]
    E -->|Fix and retest| B
    E -->|Accepted by owner| F[Human merge]
    F --> G[Flux tracks dev]
```

Python 3.9+, Git and authenticated GitHub CLI are required. Run these commands from the checkout with the workflow installed.

```sh
python scripts/agent_pr.py start health-docs
# Make the change, test, review and commit selected paths.
python scripts/agent_pr.py submit /path/to/pr-body.md
```

The helper publishes committed changes and creates or reuses a draft targeting dev. Codex coordinates review in the active session. A plain git push does not run a model. GitHub Actions provide CI evidence. The local agent has no authority to approve a PR. For an updated PR repeat submit and review against the new head.

The skill follows [the decision policy](../.agents/skills/security-review/references/policy.md). Example: a pending Gitleaks run means INCOMPLETE even if Checkov succeeded. A new commit makes the previous report stale. A policy violation takes precedence over missing evidence. Use offline fixtures to test decisions without a cluster.

## Repository settings

For server enforcement, require pull requests on dev, disallow force pushes and select required checks that run on every PR. Keep path-filtered checks conditional. For a solo repo, requiring another human approval needs an eligible second reviewer. Verify the ruleset before depending on enforcement. Promote stable snapshots separately via dev to main. Roll back a merged change via a reviewed revert PR to dev.
