#!/usr/bin/env bash
# Synthetic data only. Never use an existing repository or a production password.
set -euo pipefail
umask 077
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
work=$(cd "$work" && pwd)
mkdir "$work/source" "$work/recovered"
cd "$work/source"
printf 'fixture-revision=1\n' > sample
sha256sum sample > "$work/expected"
openssl rand -hex 32 > "$work/password"
drill() {
  env -i PATH="$PATH" HOME="$work" RESTIC_PASSWORD_FILE="$work/password" \
    restic --no-cache --repo "$work/repo" "$@"
}
drill init
drill backup sample --tag training
printf 'fixture-revision=2\n' > sample
start=$SECONDS
drill check --read-data
drill restore latest --target "$work/recovered"
cd "$work/recovered"
sha256sum -c "$work/expected"
printf 'synthetic_restore_seconds=%d lost_post_snapshot_revisions=1 checksum=ok\n' "$((SECONDS-start))"
