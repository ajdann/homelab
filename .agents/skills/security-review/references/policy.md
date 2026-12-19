# Review contract

Read SECURITY.md, AGENTS.md and the relevant workflows at the base revision. Compare proposed changes to those rules. Base-branch controls continue to apply when a PR edits or removes them.

- All changes require a successful Gitleaks check for the reviewed revision. Inspect coverage of .gitleaks.toml and SOPS conventions for changed secret manifests by metadata only. A filename alone cannot establish encryption. Never decrypt.
- Kubernetes changes require successful YAML Lint and Kustomize Validation plus evidence for applicable Enforce policies. Follow the active overlay, separately reconciled Flux resources and kyverno/base/policies/kustomization.yaml. Use each policy's mode, matching rules and exceptions. For changed workloads require an evaluation of the effective manifest. Record applicable Audit results as advisory.
- For infrastructure configuration consult available Trivy config, Checkov and Kubesec reports within their configured paths. Record unavailable advisory reports explicitly. Checkov soft_fail and Kubesec's ignored exit status require reading results. A confirmed breach of a mandatory project rule overrides a green job.
- For automation and policy edits review permission scope, authority to deploy, secret handling, and preservation of existing controls. Cite changed lines. Check workflow logic and tests separately from the policy decision.
- Runtime observations are outside this offline review. Mark inapplicable controls na with a reason. Record missing mandatory evidence as missing, optional evidence gaps as advisory. For exempt include the approved exception reference, target and validity.

Apply the first matching decision. Always retain missing controls even when blocked.

1. BLOCK for a confirmed mandatory rule violation (violation).
2. INCOMPLETE for missing, stale, pending, contradictory or failed-to-run mandatory checks (missing).
3. WARN for advisory deviations or optional coverage gaps (advisory).
4. PASS only with all applicable mandatory checks satisfied or explicitly exempt and no open concerns.

Only PASS is eligible for routine human review. WARN requires a documented human decision. BLOCK and INCOMPLETE require correction or evidence and another review. No outcome authorizes merge.
