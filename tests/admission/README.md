# Offline Pod admission

Run `kyverno test tests/admission` from the root. The synthetic Pods isolate rule behavior and must never be applied. The three policies enforce on admission. Audit reports alone would allow the request. The render check needs Kustomize and PyYAML.

The kured namespace skips baseline and privileged checks for **all** Pod creators. The security context rule matches in isolation. The active host-security-workloads PolicyException additionally exempts kured from all three rules. The platform owner should review namespace writers and any PolicyException resources on every upgrade. No automatic expiry is configured. See rendered.py for the full namespace sets. These fixtures test individual rules, not the combined webhook decision.

Before sign-off, record bindings with cluster scope, effective Pod token mounts and their audiences, K3s secrets-encryption status and a redacted audit record for a rejected request. Keep keys, tokens and request bodies out of evidence.
