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

The `home.lab` CA is not publicly trusted, so each consumer must trust it. In-cluster pods trust it centrally
via **trust-manager + Kyverno** (see below); browsers and the API server are configured out-of-band.

| Consumer | How it trusts `dex.home.lab` / `*.home.lab` |
|----------|---------------------------------------------|
| Your machines / browsers | **Install the CA cert** (`home-lab-ca`) in the OS/browser trust store. |
| kube-apiserver | `--oidc-ca-file` = CA extracted to the node at bootstrap (for `dex.home.lab` JWKS). |
| In-cluster pods (Go apps) | **Central bundle** — namespace labelled `homelab.io/trust-ca=true`; Kyverno mounts the CA bundle and sets `SSL_CERT_FILE` (no per-app config). Covers Gitea, Grafana, Headlamp, Policy Reporter. |

## Central pod CA trust (trust-manager + Kyverno) — homelab standard

There is no native Kubernetes setting to make every pod trust a custom CA (a pod's trust store comes from its
image). The homelab distributes and injects the CA centrally:

```
cert-manager secret home-lab-ca (tls.crt)
   └─> trust-manager Bundle "homelab-ca-bundle" (public CAs + home.lab CA)
          └─> ConfigMap homelab-ca-bundle  (synced into every ns labelled homelab.io/trust-ca=true)
                 └─> Kyverno ClusterPolicy inject-homelab-ca
                        └─> mounts /etc/homelab-ca/ca-certificates.crt + sets SSL_CERT_FILE on each pod
```

- **trust-manager** — `kubernetes/infrastructure/trust-manager` (chart in cert-manager ns; the Bundle CRD is
  vendored in `base/bundle-crd.yaml` so Flux applies it before the `Bundle` CR).
- **Bundle** — `useDefaultCAs: true` (keeps public HTTPS working under `SSL_CERT_FILE`) **+** the local
  `home-lab-ca` secret. Written as ConfigMap key `ca-certificates.crt`.
- **Kyverno** — `kubernetes/infrastructure/kyverno/base/policies/inject-homelab-ca.yaml` (mutate; injects into
  containers **and** init containers, e.g. Gitea's `configure-gitea`).

### Opt a namespace in

```yaml
metadata:
  labels:
    homelab.io/trust-ca: 'true'
```

That's it — trust-manager creates the bundle ConfigMap there and Kyverno injects it into that namespace's
pods on next rollout. Works for Go / OpenSSL / Python apps (honour `SSL_CERT_FILE`). **Node.js** apps need
`NODE_EXTRA_CA_CERTS` instead, so `immich` / `nextcloud` / `seafile` still use per-app `*-ca-trust`
Certificates for now (future work).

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
