#!/usr/bin/env bash
# Remove Tailscale tailnet devices whose hostnames match a regex, freeing MagicDNS
# names (e.g. tailscale-operator vs tailscale-operator-1) before reprovisioning.
#
# Prerequisites: curl, jq
# Credentials: repo secrets/.env — TAILSCALE_CLIENT_ID, TAILSCALE_CLIENT_SECRET
#
# OAuth: the client must be allowed to delete devices. In the admin console OAuth
# client, add a scope such as "Devices" write/remove (wording varies). The minimal
# scopes used only for the in-cluster operator secret may be read-only; extend
# this client or create a separate automation client with device removal.
#
# Usage:
#   ./scripts/tailscale-prune-devices.sh
#   ./scripts/tailscale-prune-devices.sh --all-with-tag tag:k8s-operator --all-with-tag tag:k8s
#   ./scripts/tailscale-prune-devices.sh --hostname-regex '^homepage(-[0-9]+)?$'
#   ./scripts/tailscale-prune-devices.sh --k8s-operator-duplicates
#   ./scripts/tailscale-prune-devices.sh --execute
#   ./scripts/tailscale-prune-devices.sh --execute --yes
#
# Typical workflow: `make vagrant-cluster` runs this automatically (via Makefile) when the Vagrant VM
# is not running, before `vagrant up`. You can still invoke this script by hand if needed.
set -euo pipefail

TS_API="https://api.tailscale.com/api/v2"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
ENV_FILE="${HOMELAB_ENV_FILE:-$REPO_ROOT/secrets/.env}"

HOSTNAME_REGEX='^tailscale-operator(-[0-9]+)?$'
EXECUTE=0
SKIP_CONFIRM=0
K8S_OPERATOR_DUPES=0
FILTER_TAG="tag:k8s-operator"
STALE_MINUTES=15
FILTER_TAGS_BY_AGE=0
# If non-empty, delete every device that has any of these tags (mutually exclusive with --k8s-operator-duplicates).
ALL_WITH_TAGS=()

usage() {
  cat <<'EOF'
Remove Tailscale devices whose hostnames match a jq regex (default: tailscale-operator*),
or all devices that have any of the given ACL tags.

Usage: scripts/tailscale-prune-devices.sh [options]

  --hostname-regex <re>   jq RE2 regex (default: ^tailscale-operator(-[0-9]+)?$)
  --all-with-tag <tag:...>  list/delete every device that has at least one of these tags (repeatable).
                            Example: --all-with-tag tag:k8s-operator --all-with-tag tag:k8s
                            Use before bringing up a fresh VM for a clean MagicDNS namespace.
                            Your OAuth client must be allowed to delete those devices (ACL tagOwners).
                            Mutually exclusive with --k8s-operator-duplicates.
  --k8s-operator-duplicates  prune stale duplicate hostnames for Kubernetes operator-created devices
                             (filters by tag:k8s-operator, keeps newest per base name, deletes older stale devices)
  --tag <tag:...>         when using --k8s-operator-duplicates, only consider devices with this tag
                          (default: tag:k8s-operator)
  --stale-minutes <n>     only delete devices whose lastSeen is older than n minutes
                          (default: 15)
  --execute               DELETE each match (otherwise list only)
  --yes                   non-interactive (use with make CONFIRM=1)
  -h, --help              this text

Requires secrets/.env OAuth with permission to remove devices from the tailnet.
EOF
  exit 0
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --hostname-regex)
      HOSTNAME_REGEX="$2"
      shift 2
      ;;
    --k8s-operator-duplicates)
      K8S_OPERATOR_DUPES=1
      shift
      ;;
    --all-with-tag)
      if [[ $# -lt 2 ]]; then
        echo "error: --all-with-tag requires a value (e.g. tag:k8s-operator)" >&2
        exit 1
      fi
      ALL_WITH_TAGS+=("$2")
      shift 2
      ;;
    --tag)
      FILTER_TAG="$2"
      shift 2
      ;;
    --stale-minutes)
      if [[ $# -lt 2 || ! "$2" =~ ^(0|[1-9][0-9]*)$ ]]; then
        echo "error: --stale-minutes requires a non-negative integer" >&2
        exit 1
      fi
      STALE_MINUTES="$2"
      FILTER_TAGS_BY_AGE=1
      shift 2
      ;;
    --execute)
      EXECUTE=1
      shift
      ;;
    --yes)
      SKIP_CONFIRM=1
      shift
      ;;
    -h | --help)
      usage
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage
      ;;
  esac
done

if [[ ${#ALL_WITH_TAGS[@]} -gt 0 && "$K8S_OPERATOR_DUPES" -eq 1 ]]; then
  echo "error: --all-with-tag and --k8s-operator-duplicates cannot be used together" >&2
  exit 1
fi

if [[ ! -f "$ENV_FILE" ]]; then
  echo "error: env file not found: $ENV_FILE" >&2
  echo "Set HOMELAB_ENV_FILE or place secrets/.env at $REPO_ROOT/secrets/.env" >&2
  exit 1
fi

read_env_var() {
  local key="$1"
  grep "^${key}=" "$ENV_FILE" | head -1 | cut -d= -f2- | tr -d '\r\n' | sed 's/^[[:space:]"'"'"']*//;s/[[:space:]"'"'"']*$//'
}

client_id=$(read_env_var TAILSCALE_CLIENT_ID)
client_secret=$(read_env_var TAILSCALE_CLIENT_SECRET)
if [[ -z "$client_id" || -z "$client_secret" ]]; then
  echo "error: TAILSCALE_CLIENT_ID / TAILSCALE_CLIENT_SECRET missing in $ENV_FILE" >&2
  exit 1
fi

oauth_tmp=$(mktemp)
oauth_http=$(curl -sS -o "$oauth_tmp" -w '%{http_code}' -X POST "$TS_API/oauth/token" \
  -d "client_id=$client_id" \
  -d "client_secret=$client_secret" \
  -d "grant_type=client_credentials") || {
  echo "error: OAuth token exchange request failed" >&2
  rm -f "$oauth_tmp"
  exit 1
}

if [[ "$oauth_http" != "200" ]]; then
  echo "error: OAuth token exchange failed (HTTP $oauth_http): $(tr -d '\n' < "$oauth_tmp")" >&2
  echo "Fix TAILSCALE_CLIENT_ID / TAILSCALE_CLIENT_SECRET in $ENV_FILE (device delete scope required for --execute)." >&2
  rm -f "$oauth_tmp"
  exit 1
fi

response=$(cat "$oauth_tmp")
rm -f "$oauth_tmp"

API_TOKEN=$(echo "$response" | jq -r '.access_token // empty')
if [[ -z "$API_TOKEN" || "$API_TOKEN" == "null" ]]; then
  echo "error: OAuth response missing access_token: $response" >&2
  exit 1
fi

devices_json=$(curl -sf -H "Authorization: Bearer $API_TOKEN" "$TS_API/tailnet/-/devices") || {
  echo "error: failed to list tailnet devices" >&2
  exit 1
}

if [[ ${#ALL_WITH_TAGS[@]} -gt 0 ]]; then
  want_tags_json=$(printf '%s\n' "${ALL_WITH_TAGS[@]}" | jq -R . | jq -s -c 'unique | map(select(length > 0))')
  matches=$(echo "$devices_json" | jq -c --argjson want "$want_tags_json" \
    --argjson filterByAge "$FILTER_TAGS_BY_AGE" --argjson staleMinutes "$STALE_MINUTES" '
    (now - ($staleMinutes * 60)) as $cutoff
    | .devices[]
    | select(any((.tags // [])[]?; . as $t | ($want | index($t)) != null))
    | select($filterByAge == 0 or (
        (try (.lastSeen | sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601) catch null) as $lastSeen
        | $lastSeen != null and $lastSeen < $cutoff
      ))
    | {id, hostname, lastSeen, tags}
  ')
elif [[ "$K8S_OPERATOR_DUPES" -eq 1 ]]; then
  # Build a deletion list for stale duplicates created by the k8s operator.
  #
  # Rules:
  # - Only consider devices tagged with FILTER_TAG (default tag:k8s-operator)
  # - A "base" hostname is the part before a trailing "-<n>" suffix (e.g. headlamp-1 -> headlamp)
  # - For each base, keep the newest device (by lastSeen; empty lastSeen treated as old)
  # - Delete the other devices only if their lastSeen is older than STALE_MINUTES
  #
  # This is intentionally conservative: it avoids deleting a freshly re-registered device while
  # something is still reconciling.
  matches=$(echo "$devices_json" | jq -c \
    --arg tag "$FILTER_TAG" \
    --argjson staleMinutes "$STALE_MINUTES" '
    def ts_epoch: (if (.lastSeen // "") == "" then 0 else (.lastSeen | fromdateiso8601) end);
    def base_name: (.hostname | sub("-[0-9]+$"; ""));
    def has_tag: ((.tags // []) | index($tag)) != null;

    # Candidate set (operator-created devices)
    [ .devices[] | select(.hostname? and has_tag) | {id, hostname, lastSeen, epoch: ts_epoch, base: base_name} ]
    as $d
    | (now - ($staleMinutes * 60)) as $cutoff

    # Group by base and decide keep/delete
    | $d
    | group_by(.base)
    | map(
        sort_by(.epoch) as $sorted
        | ($sorted[-1]) as $keep
        | $sorted[0:-1]
        | map(select(.epoch < $cutoff) | {id, hostname, lastSeen, base: .base, keep_id: $keep.id, keep_hostname: $keep.hostname, keep_lastSeen: $keep.lastSeen})
      )
    | add
    | .[]
  ')
else
  matches=$(echo "$devices_json" | jq -c --arg re "$HOSTNAME_REGEX" '
    .devices[]
    | select(.hostname | test($re))
    | {id, hostname, lastSeen}
  ')
fi

if [[ -z "$matches" ]]; then
  if [[ ${#ALL_WITH_TAGS[@]} -gt 0 ]]; then
    echo "No devices found with any of these tags: ${ALL_WITH_TAGS[*]}"
  elif [[ "$K8S_OPERATOR_DUPES" -eq 1 ]]; then
    echo "No stale duplicate k8s-operator devices found (tag=$FILTER_TAG stale_minutes=$STALE_MINUTES)"
  else
    echo "No devices match hostname regex: $HOSTNAME_REGEX"
  fi
  exit 0
fi

if [[ ${#ALL_WITH_TAGS[@]} -gt 0 ]]; then
  echo "Mode: all devices with any tag in: ${ALL_WITH_TAGS[*]}"
  echo "Matches (every listed device will be deleted if you use --execute):"
  echo "$matches" | jq -r '"  " + .hostname + "  id=" + .id + "  lastSeen=" + (.lastSeen // "?") + "  tags=" + ((.tags // []) | join(","))'
elif [[ "$K8S_OPERATOR_DUPES" -eq 1 ]]; then
  echo "Mode: k8s-operator duplicates"
  echo "Filter tag: $FILTER_TAG"
  echo "Stale minutes: $STALE_MINUTES"
  echo "Will delete (stale duplicates only):"
  echo "$matches" | jq -r '"  " + .hostname + "  id=" + .id + "  lastSeen=" + (.lastSeen // "?") + "  (keeping " + .keep_hostname + " id=" + .keep_id + " lastSeen=" + (.keep_lastSeen // "?") + ")"'
else
  echo "Hostname regex: $HOSTNAME_REGEX"
  echo "Matches:"
  echo "$matches" | jq -r '"  " + .hostname + "  id=" + .id + "  lastSeen=" + (.lastSeen // "?")'
fi

if [[ "$EXECUTE" -eq 0 ]]; then
  echo ""
  if [[ ${#ALL_WITH_TAGS[@]} -gt 0 ]]; then
    echo "Dry-run only. Re-run with --execute to delete all devices matching tags: ${ALL_WITH_TAGS[*]}"
  elif [[ "$K8S_OPERATOR_DUPES" -eq 1 ]]; then
    echo "Dry-run only. Re-run with --execute to delete stale duplicates."
  else
    echo "Dry-run only. Re-run with --execute to delete."
  fi
  exit 0
fi

if [[ ${#ALL_WITH_TAGS[@]} -gt 0 && "$SKIP_CONFIRM" -eq 0 ]]; then
  echo ""
  echo "WARNING: This deletes every tailnet device with any of these tags: ${ALL_WITH_TAGS[*]}" >&2
fi

if [[ "$SKIP_CONFIRM" -eq 0 ]]; then
  echo ""
  read -r -p "Delete these devices from your tailnet? [y/N] " ans
  if [[ ! "${ans,,}" =~ ^y(es)?$ ]]; then
    echo "Aborted."
    exit 1
  fi
fi

deleted=0
errors=0
while IFS= read -r line; do
  [[ -z "$line" ]] && continue
  id=$(echo "$line" | jq -r '.id')
  hn=$(echo "$line" | jq -r '.hostname')
  tmp=$(mktemp)
  code=$(curl -sS -o "$tmp" -w "%{http_code}" -X DELETE \
    -H "Authorization: Bearer $API_TOKEN" \
    "$TS_API/device/$id")
  if [[ "$code" == "200" ]]; then
    echo "Deleted $hn ($id)"
    deleted=$((deleted + 1))
  else
    echo "Failed DELETE $hn ($id) HTTP $code" >&2
    [[ -s "$tmp" ]] && cat "$tmp" >&2
    errors=$((errors + 1))
  fi
  rm -f "$tmp"
done <<< "$matches"

echo "Done: deleted=$deleted errors=$errors"
if [[ "$errors" -gt 0 ]]; then
  echo "If HTTP was 403, add device removal / devices write scope to your OAuth client." >&2
  exit 1
fi
