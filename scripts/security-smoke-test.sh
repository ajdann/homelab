#!/usr/bin/env bash
# security-smoke-test.sh - verify the homelab still works after applying network
# policies / PSA / firewall restrictions. The safety net for the audit->enforce rollouts
# in docs/research/security-hardening.md (run BEFORE and AFTER each change).
#
# Runs ON the k3s node (uses `k3s kubectl`), like scripts/debugging/netpol-verify.sh:
#   ssh root@<node> 'bash -s' < scripts/security-smoke-test.sh
#   (or) ansible k3s-master-1 -i infra/ansible/inventory/<inv>.yaml -b -m script -a scripts/security-smoke-test.sh
#
# Exit code: 0 if all POSITIVE checks pass and no GUARDRAIL (deny) is breached; non-zero otherwise.
# GUARDRAIL checks that cannot run (e.g. probe pod could not start) are SKIPPED, not failed.
set -uo pipefail

KUBECTL="k3s kubectl"
INGRESS_HOST="${INGRESS_HOST:-dex.home.lab}"     # app that resolves on the node (/etc/hosts -> 127.0.0.1:443)
CROSSNS_TARGET="${CROSSNS_TARGET:-dex.dex.svc.cluster.local:5556}"  # a default-deny-ingress service
PROBE_NS="${PROBE_NS:-default}"
PROBE_IMAGE="${PROBE_IMAGE:-curlimages/curl:8.10.1}"

PASS=0; FAIL=0; SKIP=0
ok()   { echo "  [PASS] $*"; PASS=$((PASS+1)); }
bad()  { echo "  [FAIL] $*"; FAIL=$((FAIL+1)); }
skip() { echo "  [SKIP] $*"; SKIP=$((SKIP+1)); }

echo "=== POSITIVE: is the homelab still working? ==="

# Nodes Ready
if $KUBECTL get nodes --no-headers 2>/dev/null | awk '{print $2}' | grep -qvx Ready; then
  bad "one or more nodes NOT Ready"; else ok "all nodes Ready"; fi

# No non-Ready pods (READY column is N/M; flag when N!=M, excluding Completed).
# (awk has no regex backreferences, so split the field and compare numerically.)
# Ephemeral trivy-operator scan/node-collector Jobs come and go (transient Init while pulling the
# scanner image / vuln DB); they are not a platform regression, so exclude them from the gate.
NOTREADY=$($KUBECTL get pods -A --no-headers 2>/dev/null \
  | awk '$4!="Completed" && $4!="Succeeded" && !($1=="trivy-system" && $2 ~ /^(scan-|node-collector)/) {split($3,a,"/"); if (a[1]!=a[2]) print $1"/"$2" ("$4")"}')
if [ -n "$NOTREADY" ]; then bad "non-ready pods:"; echo "$NOTREADY" | sed 's/^/         /';
  else ok "all pods Ready/Completed"; fi

# Flux Kustomizations Ready
NOTREC=$($KUBECTL -n flux-system get kustomizations --no-headers 2>/dev/null | awk '$3!="True"{print $1}')
if [ -n "$NOTREC" ]; then bad "Flux Kustomizations not Ready: $NOTREC"; else ok "all Flux Kustomizations Ready"; fi

# App ingress reachable (through node kernel tailscale serve -> Envoy Gateway)
CODE=$(curl -sk -o /dev/null -w '%{http_code}' --max-time 8 "https://${INGRESS_HOST}" 2>/dev/null || echo 000)
if [ "$CODE" != "000" ] && [ "$CODE" -lt 500 ]; then ok "app ingress https://${INGRESS_HOST} -> HTTP ${CODE}";
  else bad "app ingress https://${INGRESS_HOST} -> HTTP ${CODE}"; fi

# Host security services active
for svc in nftables crowdsec crowdsec-firewall-bouncer nftables-exporter; do
  if systemctl is-active --quiet "$svc"; then ok "service $svc active"; else bad "service $svc NOT active"; fi
done

# Host exporters serving locally
for hp in "crowdsec:6060" "nftables:9630"; do
  name=${hp%%:*}; port=${hp##*:}
  if curl -sf --max-time 5 "http://127.0.0.1:${port}/metrics" >/dev/null 2>&1; then ok "${name} exporter :${port} serving";
    else bad "${name} exporter :${port} not serving"; fi
done

echo
echo "=== GUARDRAIL: is isolation holding? ==="

# Backstop is default-deny on the public NIC and does NOT allow web ports
BACKSTOP=$(nft list table inet homelab_backstop 2>/dev/null)
if [ -n "$BACKSTOP" ]; then
  if printf '%s' "$BACKSTOP" | tr -s ' \t' ' ' | grep -qi 'policy drop'; then ok "nftables backstop policy=drop";
    else bad "nftables backstop is NOT default-drop"; fi
  if printf '%s' "$BACKSTOP" | grep -Eq 'dport (80|443|6443|10250)'; then
    bad "nftables backstop appears to ALLOW a sensitive public port (80/443/6443/10250)";
    else ok "nftables backstop does not allow web/API ports on public NIC"; fi
else
  skip "cannot read nftables backstop (not root?)"
fi

# Cross-namespace ingress must be DENIED into a default-deny service (best-effort probe pod)
PROBE="smoke-probe-$$"
OVERRIDES=$(cat <<JSON
{"apiVersion":"v1","spec":{"securityContext":{"runAsNonRoot":true,"runAsUser":1000,"runAsGroup":1000,"fsGroup":1000,"seccompProfile":{"type":"RuntimeDefault"}},"containers":[{"name":"c","image":"${PROBE_IMAGE}","command":["sh","-c","curl -s -o /dev/null --max-time 6 http://${CROSSNS_TARGET}; echo rc=\$?"],"securityContext":{"allowPrivilegeEscalation":false,"privileged":false,"runAsNonRoot":true,"runAsUser":1000,"readOnlyRootFilesystem":true,"capabilities":{"drop":["ALL"]},"seccompProfile":{"type":"RuntimeDefault"}}}]}}
JSON
)
OUT=$($KUBECTL -n "$PROBE_NS" run "$PROBE" --image="$PROBE_IMAGE" --restart=Never --rm -i --quiet \
  --overrides="$OVERRIDES" --command -- sh -c "curl -s -o /dev/null --max-time 6 http://${CROSSNS_TARGET}; echo rc=\$?" 2>/dev/null)
$KUBECTL -n "$PROBE_NS" delete pod "$PROBE" --ignore-not-found >/dev/null 2>&1 || true
if echo "$OUT" | grep -q 'rc=0'; then
  bad "cross-ns reach to ${CROSSNS_TARGET} SUCCEEDED (isolation breach)"
elif echo "$OUT" | grep -q 'rc='; then
  ok "cross-ns reach to ${CROSSNS_TARGET} DENIED (as expected)"
else
  skip "cross-ns probe could not run (pod launch/PSA?) - re-run or check manually"
fi

echo
echo "=== SUMMARY: PASS=$PASS FAIL=$FAIL SKIP=$SKIP ==="
[ "$FAIL" -eq 0 ] || { echo "REGRESSION DETECTED"; exit 1; }
echo "OK"
