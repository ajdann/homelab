#!/usr/bin/env bash
set -euo pipefail

KUBECTL="k3s kubectl"
TS_API="https://api.tailscale.com/api/v2"
ENV_FILE="/vagrant/secrets/.env"
NAMESPACE="tailscale"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'
BOLD='\033[1m'

pass() { echo -e "  ${GREEN}[OK]${NC}   $1"; }
fail() { echo -e "  ${RED}[FAIL]${NC} $1"; }
warn() { echo -e "  ${YELLOW}[WARN]${NC} $1"; }
info() { echo -e "  ${CYAN}[INFO]${NC} $1"; }
fix()  { echo -e "         ${BOLD}Fix:${NC} $1"; }
section() { echo -e "\n${BOLD}--- $1 ---${NC}"; }

ISSUES=0
issue() { ISSUES=$((ISSUES + 1)); }

# ── OAuth Token ──────────────────────────────────────────────────────
get_api_token() {
  if [[ ! -f "$ENV_FILE" ]]; then
    warn "secrets/.env not found — skipping Tailscale API checks"
    return 1
  fi

  local client_id client_secret
  client_id=$(grep '^TAILSCALE_CLIENT_ID=' "$ENV_FILE" | cut -d= -f2 | tr -d ' ')
  client_secret=$(grep '^TAILSCALE_CLIENT_SECRET=' "$ENV_FILE" | cut -d= -f2 | tr -d ' ')

  if [[ -z "$client_id" || -z "$client_secret" ]]; then
    warn "TAILSCALE_CLIENT_ID or TAILSCALE_CLIENT_SECRET missing from .env"
    return 1
  fi

  local response
  response=$(curl -sf -X POST "$TS_API/oauth/token" \
    -d "client_id=$client_id" \
    -d "client_secret=$client_secret" \
    -d "grant_type=client_credentials" 2>/dev/null) || {
    fail "OAuth token exchange failed — check CLIENT_ID/SECRET"
    issue
    return 1
  }

  API_TOKEN=$(echo "$response" | jq -r '.access_token // empty')
  if [[ -z "$API_TOKEN" ]]; then
    fail "OAuth response missing access_token"
    issue
    return 1
  fi

  pass "OAuth token acquired (short-lived)"
  return 0
}

api_get() {
  curl -sf -H "Authorization: Bearer $API_TOKEN" "$TS_API/$1" 2>/dev/null
}

# ══════════════════════════════════════════════════════════════════════
echo -e "\n${BOLD}====== TAILSCALE DIAGNOSTIC REPORT ======${NC}"
echo "Timestamp: $(date -Iseconds)"

# ── 1. Cluster-side checks ───────────────────────────────────────────
section "Operator Deployment"

deploy_json=$($KUBECTL get deployment operator -n "$NAMESPACE" -o json 2>/dev/null) || {
  fail "Operator deployment not found in namespace '$NAMESPACE'"
  issue
  deploy_json=""
}

if [[ -n "$deploy_json" ]]; then
  ready=$(echo "$deploy_json" | jq -r '.status.readyReplicas // 0')
  desired=$(echo "$deploy_json" | jq -r '.spec.replicas // 1')
  if [[ "$ready" -ge "$desired" && "$ready" -gt 0 ]]; then
    pass "Operator running ($ready/$desired replicas)"
  else
    fail "Operator not ready ($ready/$desired replicas)"
    issue
    fix "kubectl rollout restart deployment/operator -n $NAMESPACE"
  fi
fi

section "TLS Certificate Health"

cert_errors=$($KUBECTL logs deployment/operator -n "$NAMESPACE" --tail=50 2>/dev/null | grep -c "TLS handshake error" || true)
if [[ "$cert_errors" -gt 0 ]]; then
  fail "TLS cert provisioning errors detected ($cert_errors in last 50 log lines)"
  issue
  fix "kubectl delete secret -n $NAMESPACE operator && kubectl delete pod -n $NAMESPACE -l app=operator"
else
  pass "No TLS cert errors in recent logs"
fi

acme_errors=$($KUBECTL logs deployment/operator -n "$NAMESPACE" --tail=50 2>/dev/null | grep -c "context deadline exceeded" || true)
if [[ "$acme_errors" -gt 0 ]]; then
  warn "ACME/cert deadline timeouts detected ($acme_errors) — likely stale operator state"
  issue
  fix "kubectl delete secret -n $NAMESPACE operator && kubectl rollout restart deployment/operator -n $NAMESPACE"
fi

section "Operator State Secret"

secret_json=$($KUBECTL get secret operator -n "$NAMESPACE" -o json 2>/dev/null) || {
  info "Operator state secret not found (may be embedded or freshly created)"
  secret_json=""
}

if [[ -n "$secret_json" ]]; then
  created=$(echo "$secret_json" | jq -r '.metadata.creationTimestamp // empty')
  if [[ -n "$created" ]]; then
    info "State secret created: $created"
  fi
fi

section "Tailscale Proxy Pods"

proxy_pods=$($KUBECTL get pods -n "$NAMESPACE" --no-headers -l "app!=operator" 2>/dev/null || true)
if [[ -z "$proxy_pods" ]]; then
  warn "No Tailscale proxy pods found"
else
  total=$(echo "$proxy_pods" | wc -l)
  running=$(echo "$proxy_pods" | grep -c "Running" || true)
  if [[ "$running" -eq "$total" ]]; then
    pass "All proxy pods running ($running/$total)"
  else
    warn "Some proxy pods unhealthy ($running/$total running)"
    issue
    echo "$proxy_pods" | grep -v "Running" | while read -r line; do
      fail "  $line"
    done
  fi
  echo "$proxy_pods" | while read -r line; do
    info "  $line"
  done
fi

section "Operator Pod Connectivity"

operator_pod=$($KUBECTL get pods -n "$NAMESPACE" -l app=operator -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
if [[ -n "$operator_pod" ]]; then
  dns_ok=$($KUBECTL exec -n "$NAMESPACE" "$operator_pod" -- nslookup controlplane.tailscale.com 2>/dev/null | grep -c "Address" || true)
  if [[ "$dns_ok" -ge 2 ]]; then
    pass "DNS resolution working from operator pod"
  else
    fail "DNS resolution failed from operator pod"
    issue
    fix "Check CoreDNS pods: kubectl get pods -n kube-system -l k8s-app=kube-dns"
  fi

  inet_ok=$($KUBECTL exec -n "$NAMESPACE" "$operator_pod" -- wget -q -O /dev/null --timeout=5 https://controlplane.tailscale.com 2>&1; echo $?)
  if [[ "$inet_ok" == "0" ]]; then
    pass "Internet connectivity OK from operator pod"
  else
    warn "Cannot reach controlplane.tailscale.com from operator pod"
    issue
  fi
else
  warn "Cannot find operator pod for connectivity test"
fi

# ── 2. Tailscale API checks ─────────────────────────────────────────
section "Tailscale API Authentication"

API_TOKEN=""
if get_api_token; then

  section "HTTPS Certificates (Tailnet DNS)"

  dns_json=$(api_get "tailnet/-/dns/nameservers" || true)
  if [[ -n "$dns_json" ]]; then
    https_enabled=$(echo "$dns_json" | jq -r '.dns // empty')
    info "DNS config retrieved"
  fi

  dns_prefs=$(api_get "tailnet/-/dns/preferences" || true)
  if [[ -n "$dns_prefs" ]]; then
    magic_dns=$(echo "$dns_prefs" | jq -r '.magicDNS // false')
    if [[ "$magic_dns" == "true" ]]; then
      pass "MagicDNS enabled"
    else
      fail "MagicDNS disabled — HTTPS certs require MagicDNS"
      issue
      fix "Enable MagicDNS in Tailscale admin: DNS → Enable MagicDNS"
    fi
  fi

  section "Operator Device Registration"

  devices_json=$(api_get "tailnet/-/devices" || true)
  if [[ -n "$devices_json" ]]; then
    operator_device=$(echo "$devices_json" | jq -r '.devices[] | select(.hostname == "tailscale-operator" or (.hostname | startswith("tailscale-operator"))) | {hostname, id, online: (.lastSeen as $ls | if $ls == "" then false else true end), lastSeen, os, clientVersion, addresses}' 2>/dev/null || true)

    if [[ -n "$operator_device" && "$operator_device" != "null" ]]; then
      op_hostname=$(echo "$operator_device" | jq -r '.hostname // "unknown"')
      op_online=$(echo "$devices_json" | jq -r '.devices[] | select(.hostname == "tailscale-operator" or (.hostname | startswith("tailscale-operator"))) | .lastSeen // "never"')
      op_addresses=$(echo "$operator_device" | jq -r '.addresses // [] | join(", ")')
      pass "Operator registered as '$op_hostname'"
      info "  Last seen:  $op_online"
      info "  Addresses:  $op_addresses"
    else
      fail "Operator device NOT found in tailnet devices"
      issue
      fix "Check operator OAuth secret: kubectl get secret -n $NAMESPACE operator-oauth"
      fix "Restart operator: kubectl rollout restart deployment/operator -n $NAMESPACE"
    fi

    device_count=$(echo "$devices_json" | jq '.devices | length')
    info "Total devices on tailnet: $device_count"
  else
    warn "Could not fetch device list from API"
  fi

  section "ACL Policy Verification"

  acl_json=$(api_get "tailnet/-/acl" || true)
  if [[ -n "$acl_json" ]]; then
    has_k8s_grant=$(echo "$acl_json" | jq -r '.grants // [] | map(select(.dst[] == "tag:k8s-operator")) | length')
    if [[ "$has_k8s_grant" -gt 0 ]]; then
      has_k8s_cap=$(echo "$acl_json" | jq -r '.grants // [] | map(select(.dst[] == "tag:k8s-operator") | .app // {} | keys[]) | map(select(. == "tailscale.com/cap/kubernetes")) | length')
      if [[ "$has_k8s_cap" -gt 0 ]]; then
        impersonate=$(echo "$acl_json" | jq -r '.grants[] | select(.dst[] == "tag:k8s-operator") | .app["tailscale.com/cap/kubernetes"] // [] | .[].impersonate.groups // [] | flatten[]' 2>/dev/null || true)
        if echo "$impersonate" | grep -q "system:masters"; then
          pass "ACL grants system:masters impersonation via tag:k8s-operator"
        else
          warn "ACL grant for tag:k8s-operator exists but missing system:masters impersonation"
          issue
        fi
      else
        fail "ACL grant for tag:k8s-operator missing tailscale.com/cap/kubernetes capability"
        issue
        fix "Add kubernetes capability to tag:k8s-operator grant in Tailscale ACL"
      fi
    else
      fail "No ACL grants found targeting tag:k8s-operator"
      issue
      fix "Add a grant in Tailscale ACL: src=autogroup:admin, dst=tag:k8s-operator with tailscale.com/cap/kubernetes"
    fi

    has_wildcard_acl=$(echo "$acl_json" | jq -r '.acls // [] | map(select(.src[] == "*" and .dst[] == "*:*")) | length')
    if [[ "$has_wildcard_acl" -gt 0 ]]; then
      pass "Wildcard ACL rule present (all traffic allowed)"
    else
      info "No wildcard ACL — ensure specific rules allow operator traffic"
    fi
  else
    warn "Could not fetch ACL policy from API"
  fi

else
  info "Skipping API checks (no valid credentials)"
fi

# ── Summary ──────────────────────────────────────────────────────────
echo ""
if [[ "$ISSUES" -eq 0 ]]; then
  echo -e "${BOLD}${GREEN}Result: ALL CHECKS PASSED${NC}"
else
  echo -e "${BOLD}${RED}Result: $ISSUES ISSUE(S) DETECTED${NC}"
fi
echo -e "${BOLD}========================================${NC}\n"

exit "$ISSUES"

#!/usr/bin/env bash
set -euo pipefail

KUBECTL="k3s kubectl"
TS_API="https://api.tailscale.com/api/v2"
ENV_FILE="/vagrant/secrets/.env"
NAMESPACE="tailscale"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'
BOLD='\033[1m'

pass() { echo -e "  ${GREEN}[OK]${NC}   $1"; }
fail() { echo -e "  ${RED}[FAIL]${NC} $1"; }
warn() { echo -e "  ${YELLOW}[WARN]${NC} $1"; }
info() { echo -e "  ${CYAN}[INFO]${NC} $1"; }
fix()  { echo -e "         ${BOLD}Fix:${NC} $1"; }
section() { echo -e "\n${BOLD}--- $1 ---${NC}"; }

ISSUES=0
issue() { ISSUES=$((ISSUES + 1)); }

# ── OAuth Token ──────────────────────────────────────────────────────
get_api_token() {
  if [[ ! -f "$ENV_FILE" ]]; then
    warn "secrets/.env not found — skipping Tailscale API checks"
    return 1
  fi

  local client_id client_secret
  client_id=$(grep '^TAILSCALE_CLIENT_ID=' "$ENV_FILE" | cut -d= -f2 | tr -d ' ')
  client_secret=$(grep '^TAILSCALE_CLIENT_SECRET=' "$ENV_FILE" | cut -d= -f2 | tr -d ' ')

  if [[ -z "$client_id" || -z "$client_secret" ]]; then
    warn "TAILSCALE_CLIENT_ID or TAILSCALE_CLIENT_SECRET missing from .env"
    return 1
  fi

  local response
  response=$(curl -sf -X POST "$TS_API/oauth/token" \
    -d "client_id=$client_id" \
    -d "client_secret=$client_secret" \
    -d "grant_type=client_credentials" 2>/dev/null) || {
    fail "OAuth token exchange failed — check CLIENT_ID/SECRET"
    issue
    return 1
  }

  API_TOKEN=$(echo "$response" | jq -r '.access_token // empty')
  if [[ -z "$API_TOKEN" ]]; then
    fail "OAuth response missing access_token"
    issue
    return 1
  fi

  pass "OAuth token acquired (short-lived)"
  return 0
}

api_get() {
  curl -sf -H "Authorization: Bearer $API_TOKEN" "$TS_API/$1" 2>/dev/null
}

# ══════════════════════════════════════════════════════════════════════
echo -e "\n${BOLD}====== TAILSCALE DIAGNOSTIC REPORT ======${NC}"
echo "Timestamp: $(date -Iseconds)"

# ── 1. Cluster-side checks ───────────────────────────────────────────
section "Operator Deployment"

deploy_json=$($KUBECTL get deployment operator -n "$NAMESPACE" -o json 2>/dev/null) || {
  fail "Operator deployment not found in namespace '$NAMESPACE'"
  issue
  deploy_json=""
}

if [[ -n "$deploy_json" ]]; then
  ready=$(echo "$deploy_json" | jq -r '.status.readyReplicas // 0')
  desired=$(echo "$deploy_json" | jq -r '.spec.replicas // 1')
  if [[ "$ready" -ge "$desired" && "$ready" -gt 0 ]]; then
    pass "Operator running ($ready/$desired replicas)"
  else
    fail "Operator not ready ($ready/$desired replicas)"
    issue
    fix "kubectl rollout restart deployment/operator -n $NAMESPACE"
  fi
fi

section "TLS Certificate Health"

cert_errors=$($KUBECTL logs deployment/operator -n "$NAMESPACE" --tail=50 2>/dev/null | grep -c "TLS handshake error" || true)
if [[ "$cert_errors" -gt 0 ]]; then
  fail "TLS cert provisioning errors detected ($cert_errors in last 50 log lines)"
  issue
  fix "kubectl delete secret -n $NAMESPACE operator && kubectl delete pod -n $NAMESPACE -l app=operator"
else
  pass "No TLS cert errors in recent logs"
fi

acme_errors=$($KUBECTL logs deployment/operator -n "$NAMESPACE" --tail=50 2>/dev/null | grep -c "context deadline exceeded" || true)
if [[ "$acme_errors" -gt 0 ]]; then
  warn "ACME/cert deadline timeouts detected ($acme_errors) — likely stale operator state"
  issue
  fix "kubectl delete secret -n $NAMESPACE operator && kubectl rollout restart deployment/operator -n $NAMESPACE"
fi

section "Operator State Secret"

secret_json=$($KUBECTL get secret operator -n "$NAMESPACE" -o json 2>/dev/null) || {
  info "Operator state secret not found (may be embedded or freshly created)"
  secret_json=""
}

if [[ -n "$secret_json" ]]; then
  created=$(echo "$secret_json" | jq -r '.metadata.creationTimestamp // empty')
  if [[ -n "$created" ]]; then
    info "State secret created: $created"
  fi
fi

section "Tailscale Proxy Pods"

proxy_pods=$($KUBECTL get pods -n "$NAMESPACE" --no-headers -l "app!=operator" 2>/dev/null || true)
if [[ -z "$proxy_pods" ]]; then
  warn "No Tailscale proxy pods found"
else
  total=$(echo "$proxy_pods" | wc -l)
  running=$(echo "$proxy_pods" | grep -c "Running" || true)
  if [[ "$running" -eq "$total" ]]; then
    pass "All proxy pods running ($running/$total)"
  else
    warn "Some proxy pods unhealthy ($running/$total running)"
    issue
    echo "$proxy_pods" | grep -v "Running" | while read -r line; do
      fail "  $line"
    done
  fi
  echo "$proxy_pods" | while read -r line; do
    info "  $line"
  done
fi

section "Operator Pod Connectivity"

operator_pod=$($KUBECTL get pods -n "$NAMESPACE" -l app=operator -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
if [[ -n "$operator_pod" ]]; then
  dns_ok=$($KUBECTL exec -n "$NAMESPACE" "$operator_pod" -- nslookup controlplane.tailscale.com 2>/dev/null | grep -c "Address" || true)
  if [[ "$dns_ok" -ge 2 ]]; then
    pass "DNS resolution working from operator pod"
  else
    fail "DNS resolution failed from operator pod"
    issue
    fix "Check CoreDNS pods: kubectl get pods -n kube-system -l k8s-app=kube-dns"
  fi

  inet_ok=$($KUBECTL exec -n "$NAMESPACE" "$operator_pod" -- wget -q -O /dev/null --timeout=5 https://controlplane.tailscale.com 2>&1; echo $?)
  if [[ "$inet_ok" == "0" ]]; then
    pass "Internet connectivity OK from operator pod"
  else
    warn "Cannot reach controlplane.tailscale.com from operator pod"
    issue
  fi
else
  warn "Cannot find operator pod for connectivity test"
fi

# ── 2. Tailscale API checks ─────────────────────────────────────────
section "Tailscale API Authentication"

API_TOKEN=""
if get_api_token; then

  section "HTTPS Certificates (Tailnet DNS)"

  dns_json=$(api_get "tailnet/-/dns/nameservers" || true)
  if [[ -n "$dns_json" ]]; then
    https_enabled=$(echo "$dns_json" | jq -r '.dns // empty')
    info "DNS config retrieved"
  fi

  dns_prefs=$(api_get "tailnet/-/dns/preferences" || true)
  if [[ -n "$dns_prefs" ]]; then
    magic_dns=$(echo "$dns_prefs" | jq -r '.magicDNS // false')
    if [[ "$magic_dns" == "true" ]]; then
      pass "MagicDNS enabled"
    else
      fail "MagicDNS disabled — HTTPS certs require MagicDNS"
      issue
      fix "Enable MagicDNS in Tailscale admin: DNS → Enable MagicDNS"
    fi
  fi

  section "Operator Device Registration"

  devices_json=$(api_get "tailnet/-/devices" || true)
  if [[ -n "$devices_json" ]]; then
    operator_device=$(echo "$devices_json" | jq -r '.devices[] | select(.hostname == "tailscale-operator" or (.hostname | startswith("tailscale-operator"))) | {hostname, id, online: (.lastSeen as $ls | if $ls == "" then false else true end), lastSeen, os, clientVersion, addresses}' 2>/dev/null || true)

    if [[ -n "$operator_device" && "$operator_device" != "null" ]]; then
      op_hostname=$(echo "$operator_device" | jq -r '.hostname // "unknown"')
      op_online=$(echo "$devices_json" | jq -r '.devices[] | select(.hostname == "tailscale-operator" or (.hostname | startswith("tailscale-operator"))) | .lastSeen // "never"')
      op_addresses=$(echo "$operator_device" | jq -r '.addresses // [] | join(", ")')
      pass "Operator registered as '$op_hostname'"
      info "  Last seen:  $op_online"
      info "  Addresses:  $op_addresses"
    else
      fail "Operator device NOT found in tailnet devices"
      issue
      fix "Check operator OAuth secret: kubectl get secret -n $NAMESPACE operator-oauth"
      fix "Restart operator: kubectl rollout restart deployment/operator -n $NAMESPACE"
    fi

    device_count=$(echo "$devices_json" | jq '.devices | length')
    info "Total devices on tailnet: $device_count"
  else
    warn "Could not fetch device list from API"
  fi

  section "ACL Policy Verification"

  acl_json=$(api_get "tailnet/-/acl" || true)
  if [[ -n "$acl_json" ]]; then
    has_k8s_grant=$(echo "$acl_json" | jq -r '.grants // [] | map(select(.dst[] == "tag:k8s-operator")) | length')
    if [[ "$has_k8s_grant" -gt 0 ]]; then
      has_k8s_cap=$(echo "$acl_json" | jq -r '.grants // [] | map(select(.dst[] == "tag:k8s-operator") | .app // {} | keys[]) | map(select(. == "tailscale.com/cap/kubernetes")) | length')
      if [[ "$has_k8s_cap" -gt 0 ]]; then
        impersonate=$(echo "$acl_json" | jq -r '.grants[] | select(.dst[] == "tag:k8s-operator") | .app["tailscale.com/cap/kubernetes"] // [] | .[].impersonate.groups // [] | flatten[]' 2>/dev/null || true)
        if echo "$impersonate" | grep -q "system:masters"; then
          pass "ACL grants system:masters impersonation via tag:k8s-operator"
        else
          warn "ACL grant for tag:k8s-operator exists but missing system:masters impersonation"
          issue
        fi
      else
        fail "ACL grant for tag:k8s-operator missing tailscale.com/cap/kubernetes capability"
        issue
        fix "Add kubernetes capability to tag:k8s-operator grant in Tailscale ACL"
      fi
    else
      fail "No ACL grants found targeting tag:k8s-operator"
      issue
      fix "Add a grant in Tailscale ACL: src=autogroup:admin, dst=tag:k8s-operator with tailscale.com/cap/kubernetes"
    fi

    has_wildcard_acl=$(echo "$acl_json" | jq -r '.acls // [] | map(select(.src[] == "*" and .dst[] == "*:*")) | length')
    if [[ "$has_wildcard_acl" -gt 0 ]]; then
      pass "Wildcard ACL rule present (all traffic allowed)"
    else
      info "No wildcard ACL — ensure specific rules allow operator traffic"
    fi
  else
    warn "Could not fetch ACL policy from API"
  fi

else
  info "Skipping API checks (no valid credentials)"
fi

# ── Summary ──────────────────────────────────────────────────────────
echo ""
if [[ "$ISSUES" -eq 0 ]]; then
  echo -e "${BOLD}${GREEN}Result: ALL CHECKS PASSED${NC}"
else
  echo -e "${BOLD}${RED}Result: $ISSUES ISSUE(S) DETECTED${NC}"
fi
echo -e "${BOLD}========================================${NC}\n"

exit "$ISSUES"
