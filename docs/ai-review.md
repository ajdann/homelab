# Automatic pull request review

The AI code review workflow runs offline tests on PRs to dev and main. It can publish one advisory comment for an owner's same-repository PR on open (including draft), reopen, new commits and ready-for-review. The owner's account must trigger the event. The workflow does not approve, merge or deploy.

## Enable after installation

1. Merge the security-review policy from PR #39 and the reviewer into the target branch. Verify scripts/ai_review.py and .agents/skills/security-review/references/policy.md exist on that base. For main, promote both from dev first.
2. In repository Settings → Secrets and variables → Actions, set OPENAI_API_KEY as a secret for a dedicated API project. Set AI_REVIEW_MODEL to a Responses API model ID available to that project. API usage may be billed separately. Keep repository write access restricted to trusted contributors.
3. Set the Actions variable AI_REVIEW_ENABLED to true only after approving API use and data transfer. Set it to false to disable. Never enter the key in a PR, note or workflow file.
4. Open a small draft PR with a harmless change. Check the comment SHA against the PR. Push another commit and verify the same bot comment updates. A failed run may leave an older comment. Always compare revisions.

## Data and review scope

Only the trusted base supplies the reviewer script and policy. The GitHub API supplies changed file names and patch excerpts. Source files, documentation and configuration may contain private material. The path and content filters are best effort. Review the allowlist before enabling. At most 48,000 serialized patch characters plus the policy go to the OpenAI Responses API per eligible event, with store=false. The model receives no tools. Output is displayed as text to people with PR access.

Treat the review as advice about changed lines. Missing patches, unsupported files and oversized changes reduce coverage. The local security-review skill evaluates CI evidence separately. The workflow only reports completion of comment generation. Keep it optional for merges.
