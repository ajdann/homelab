# Release checklist

Status · private draft. All items require evidence on the release candidate.

## Reproduce

- [ ] From a clean checkout of the candidate SHA, record tool versions and run `git diff --check`, YAML lint, the documented offline tests and Kustomize builds of both dev overlays. Confirm no dependency on local credentials or untracked files.
- [ ] Record loaded Flux revisions, resource measurements and effective security evidence separately. Mark untested areas explicitly.
- [ ] Confirm every public link is accessible without signing in. Use synthetic examples where evidence is private.

## Review disclosure

- [ ] Review all branches, tags and history for private material. Include deleted paths, infrastructure exports, state, endpoints, account names and certificate metadata. Rotate exposed credentials before considering history changes. Obtain separate approval for any rewrite.
- [ ] Review issues, PRs, actions logs, artifacts, releases, attachments and screenshots. Remove identities, private URLs, EXIF data, tokens, query history and live dashboard links from the proposed public package.
- [ ] Verify secret scan coverage, access settings, workflow token permissions, private integrations and fork behavior. Document outstanding exceptions and their owner.

## Promote

- [ ] Confirm actual rules on dev and main. Require PRs and current mandatory status checks, block force pushes and deletion, and test enforcement. Record any private-plan limitation. Agree on required checks from the final job names and keep advisory checks distinct.
- [ ] Promote the reviewed dev revision through a separate PR to main. Check the final commit, rollback point and release notes. Use v0.MINOR.PATCH during development, increment MINOR for new capabilities and PATCH for fixes. Tag only after approval.
- [ ] Record owner, UTC date, SHA, approved audience and publication decision. Visibility changes require explicit owner approval. If review fails keep the repository private and prepare a sanitized export separately.
