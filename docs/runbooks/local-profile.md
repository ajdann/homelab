# First local session

**Offline now.** Run `python scripts/local-profile.py` from the root with PyYAML and Kustomize. It lists Flux targets and releases without printing rendered objects. It does not resolve charts or contact the guest.

| Phase | Scope |
| --- | --- |
| Before power | Confirm VirtualBox, Vagrant, guest disk space, VM memory allocation, controller lock and private bootstrap files. Back up volumes, datastore and matching recovery keys. |
| Core | K3s, Cilium, Flux, Tailscale, Kyverno operator before policies, DNS, local CA, gateway, Dex, Prometheus, Loki/Grafana, Falco and posture jobs. |
| Optional under pressure | Immich, tracing, experimental gateway, Headlamp and image scans. Still enabled in dev. Pause only by reviewed change after checking PVC retention and dependent routes. |
| Paused | Nextcloud, Seafile, Gitea, Hermes. Verify no reconciliation reintroduces them. |

Flux follows dev with pruning. A stopped guest can reconcile immediately on boot. Check the revision and deletion plan first. A Git revert cannot recover pruned data. Preserve the old VM disk and keep an offline recovery copy.

**Only after startup approval.** Verify the provisioner interpreter, `ansible --version` and `python -m pip check` inside the controller environment. Compare the actual GitRepository revision and Flux Ready conditions to dev. Verify DNS, login, dashboard source health and the paused namespaces.

Run `bash scripts/sample-guest.sh startup` in the guest as soon as a shell is available. Repeat with steady and rollout at least five times each. Measure early boot and host headroom separately on the host. Record peaks, minimum free resources, restart counts and any eviction or OOM. Stop on resource pressure or login failure, pause further changes and restore the previous approved configuration and matching data if needed.

```csv
utc,phase,cpu_busy_pct,available_mib,var_lib_free_mib
```

Keep a private record with deployed SHA, host allocation, source health, observations and one follow-up issue per gap. No runtime measurements collected yet.
