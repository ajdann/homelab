# Identity boundaries

| Persona | Intended access | Boundary |
| --- | --- | --- |
| Portfolio viewer | Reviewed static dashboard exports with synthetic values | No Dex account, Grafana session, API token or live links |
| Operator | Read deployment status in dex only | Proposed homelab-operators group, namespace Role in examples/access. Status subresource responses may include deployment specs. Trusted operators only. |
| Administrator | Private maintenance and recovery | Dedicated admin identity and separate offline emergency credentials |

Dex discovery is routed through Envoy at the configured issuer. K3s uses the Headlamp client audience and email claim. The groups claim depends on the Ansible group setting. Existing Headlamp bindings grant cluster-wide view, node reads and self checks to the admin group and a fallback user. These grants are additive. Grafana maps admin to Admin and otherwise Viewer. Even Viewer can query private data.

Run `python tests/access.py` with Kustomize and PyYAML. This example grants nothing through Flux. Before adoption:

1. Confirm the static admin still works and test a separate emergency console login. Inventory all clients, redirect URLs, existing bindings and session lifetimes. Preserve recovery material offline.
2. Require upstream MFA and verified email. Restrict group writers and reserve system group names. Confirm issuer, audience and exact groups without retaining tokens. Verify Dex egress can reach the chosen identity source.
3. With distinct test logins, check `kubectl auth can-i get deployments.apps --subresource=status -n dex`, secret reads, exec, role edits and cross-namespace access. Compare to fixtures. Confirm existing bindings grant no extra access.
4. Remove a test group membership, revoke refresh tokens and app sessions, then check again after ID token expiry. Record the longest remaining session. Remove fallback access only after replacement and emergency login succeed.

On lockout use the private console, revert the identity change and verify existing login. Rotate any used emergency credentials and review the audit trail.
