# Certificates & TLS

Two independent PKI paths:

1. **Local CA for `*.home.lab`** (cert-manager) — TLS for all app ingress at the Envoy Gateway.
2. **Tailscale MagicDNS certs** — TLS for the Kubernetes API proxy (publicly-trusted, managed by Tailscale).

## Local CA for the custom domain

Managed by **cert-manager** (`kubernetes/infrastructure/cert-manager`). CRDs are pre-installed at bootstrap
so the issuers/cert apply cleanly on a fresh cluster (Ansible `cilium-bootstrap.yaml`).

Chain (`cert-manager/issuers/base`):

```
selfsigned (ClusterIssuer)
   └─> home-lab-ca (Certificate, isCA, CN=home.lab-local-ca, 10y)  -> secret home-lab-ca (ns cert-manager)
          └─> home-lab-ca (ClusterIssuer)
                 └─> home-lab-wildcard (Certificate: *.home.lab + home.lab, 1y)  -> secret home-lab-tls (ns gateway)
```

- The Envoy Gateway HTTPS listener terminates TLS with **`home-lab-tls`** (`*.home.lab`). cert-manager
  auto-renews; the root CA is valid 10 years.

## Trusting the CA (who needs it)

The `home.lab` CA is not publicly trusted, so each consumer must trust it (or skip verification):

| Consumer | How it trusts `dex.home.lab` / `*.home.lab` |
|----------|---------------------------------------------|
| Your machines / browsers | **Install the CA cert** (`home-lab-ca`) in the OS/browser trust store. |
| kube-apiserver | `--oidc-ca-file` = CA extracted to the node at bootstrap (for `dex.home.lab` JWKS). |
| Headlamp (pod) | `-oidc-skip-tls-verify` (chart postRenderer). |
| Policy Reporter (pod) | `skipTLS: "true"` in its OIDC secret. |
| Grafana (pod) | N/A — uses the **internal HTTP** Dex service for backend calls (only `auth_url` is external). |

### Export the CA cert (to install on your machines)

```bash
kubectl -n cert-manager get secret home-lab-ca -o jsonpath='{.data.tls\.crt}' | base64 -d > home-lab-ca.crt
```

Install `home-lab-ca.crt` as a trusted root, then browse `https://<app>.home.lab` without warnings.

## Tailscale API-proxy certs

The Kubernetes API proxy uses Tailscale MagicDNS HTTPS certificates (enable **HTTPS Certificates** in the
Tailscale admin console). Independent of the local CA. See [tailscale.md](tailscale.md).

## Reference

- Ingress/TLS termination flow: [networking.md](networking.md)
- OIDC consumers of `dex.home.lab`: [identity.md](identity.md)
