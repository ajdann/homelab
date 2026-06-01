# Debugging scripts

Small, **manual** helpers for homelab troubleshooting. Run from your machine or from **Vagrant** (`cd /vagrant` so paths match).

| Script | Purpose |
|--------|---------|
| `diag-headlamp-oidc.sh` | Flux GitRepo/Kustomization, Headlamp OIDC Secret, Pocket ID pods, K3s apiserver OIDC file, issuer DNS + discovery reachability from the node, `headlamp-oidc-view` RBAC |
| `check-oidc-discovery.sh` | Quick **curl** of Pocket ID issuer `.well-known/openid-configuration` from the node (uses `TAILSCALE_DOMAIN` from `secrets/.env` on Vagrant `/vagrant` paths). |
| `check-pocket-id-oidc.sh` | Pocket ID pod/Service health, in-cluster + node OIDC discovery, K3s apiserver issuer (expect `pocket-id`). |
| `check-trivy-operator.sh` | Trivy Operator pods, `ClusterComplianceReport`, ServiceMonitor, sample metrics hint. |
| `inspect-view-nodes.sh` | Prints **which rules** in a `ClusterRole` (default `view`) mention `nodes` — useful when debugging **403** on `/api/v1/nodes`. |
| `apply-headlamp-oidc-nodes-rbac.sh` + `headlamp-oidc-nodes-rbac.yaml` | **Manual** apply of the view + nodes RBAC (same idea as Flux/Ansible); use if GitOps is broken and you need a one-off fix. Prefer Flux as source of truth. |
| `analyze-cluster-resources.sh` | Prometheus instant queries + `kubectl top` snapshot (load, CPU by mode, top pods) — run on the node via SSH pipe. |
| `apply-low-resource-profile.sh` / `verify-low-resource-apply.sh` | Force Flux reconcile and check Kubescape prune + HelmRelease status after low-resource Git changes. |
| `check-authentik-grafana-app.sh` / `test-grafana-oauth.sh` | Authentik rollback helpers; Grafana OAuth authorize test via in-cluster Pocket ID. |
| `restore-authentik-provider-secrets.sh` | Emergency restore of Authentik provider blueprint Secrets (Gitea/Nextcloud) if a bad patch wiped `stringData`. |

**Example (inside `k3s-master-1`):**

```bash
bash /vagrant/scripts/debugging/diag-headlamp-oidc.sh
```

Requires `sudo` + K3s kubeconfig (script defaults to `sudo kubectl --kubeconfig=/etc/rancher/k3s/k3s.yaml`).

### API 401 after OIDC login (token looks fine in DevTools)

If the `id_token` has the right `iss`, `aud`, `email`, and `groups`, but Headlamp still gets **401** on cluster API calls, the usual cause is **kube-apiserver on the node** failing to **resolve the issuer host** and load **JWKS** (it does that outside the cluster, using the node’s resolver — not CoreDNS). **MagicDNS** names such as `*.ts.net` only work where Tailscale DNS is in effect (often: install/join Tailscale on the k3s node, or point `k3s_apiserver_oidc_issuer_url` at a hostname the node can resolve, or use `/etc/hosts`). Re-run the script and check the **Apiserver host: issuer DNS + OIDC discovery** section.

## Headlamp / Pocket ID: inspecting the `id_token` payload

You almost never need the **signature**; you want the **middle part** of the JWT (payload JSON) or the decoded claims.

**Important:** Current Headlamp often keeps OIDC tokens in **httpOnly cookies** (server-side session), **not** in `localStorage`. Keys like `cached-current-theme`, `headlamp-userId`, and `settings` are normal UI data — they are **not** the OIDC JWT.

### Option A — Network tab (most reliable)

1. **F12** → **Network** → enable **Preserve log**.
2. Use Headlamp until it hits the API (open a cluster view or refresh the workloads page).
3. Click a failing or successful request to Headlamp’s backend (same host as the UI, paths often under `/clusters/...`).
4. Open **Headers** → **Request headers** → find **`Authorization: Bearer eyJ...`**.
5. Copy only the part after `Bearer ` (the JWT). Decode locally (Option D) or in [jwt.io](https://jwt.io) **offline**; share **only the payload JSON** if asking for help.

### Option B — Application → Cookies

1. **F12** → **Application** → **Cookies** → your Headlamp origin.
2. Look for cookies whose names suggest auth/session (exact names vary by Headlamp version).
3. **HttpOnly** cookies still show a **Value** in Chrome’s cookie table for debugging; page JavaScript cannot read them, but you can copy the value from DevTools if present.

### Option C — Older / alternate builds (storage)

Some builds may still put a JWT in **Session storage**; check there if cookies + Network show nothing obvious.

### Option D — Decode locally (no third-party site)

```bash
# TOKEN = full JWT (three dot-separated parts), e.g. from Authorization: Bearer
echo "$TOKEN" | cut -d. -f2 | tr '_-' '/+' | base64 -d 2>/dev/null | jq .
```

If `jq` is missing, omit `| jq .` and read the JSON manually.

### What to paste when asking for help

Prefer the **decoded payload JSON** (fields like `iss`, `aud`, `email`, `groups`, `sub`) with **secrets removed**. Do not paste `client_secret` or long-lived refresh tokens.
