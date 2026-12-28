#!/usr/bin/env bash
set -euo pipefail

root=${1:?Pass an absolute controller install directory}
[[ $root = /* ]]
lock="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/requirements.txt"

python_version=3.13.18
build=20261215
sha256=ff74eb4cbfedf13968cb04545b4626bbcd1c05bf976f7dbaa625cb5143ef44b7
asset="cpython-${python_version}%2B${build}-x86_64-unknown-linux-gnu-install_only_stripped.tar.gz"

[[ $(uname -s) == Linux && $(uname -m) == x86_64 ]] || {
  echo 'The Ansible controller bundle requires x86_64 Linux.' >&2
  exit 1
}

mkdir -p -- "$root"
exec 9>"$root/.install.lock"
flock 9
stage=$(mktemp -d "$root/.install.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT

runtime="$root/python-$python_version-$build"
if [[ ! -x $runtime/bin/python3 ]]; then
  curl --fail --silent --show-error --location --retry 3 \
    "https://github.com/astral-sh/python-build-standalone/releases/download/$build/$asset" \
    -o "$stage/python.tar.gz"
  printf '%s  %s\n' "$sha256" "$stage/python.tar.gz" | sha256sum -c -
  mkdir "$stage/python"
  tar --extract --gzip --file "$stage/python.tar.gz" --directory "$stage/python" \
    --strip-components=1 --no-same-owner
  "$stage/python/bin/python3" --version
  mv -T -- "$stage/python" "$runtime"
fi

lock_hash=$(sha256sum "$lock")
lock_hash=${lock_hash%% *}
env_dir="$root/env-$python_version-$build-$lock_hash"
if [[ ! -f $env_dir/.installed ]]; then
  "$runtime/bin/python3" -m venv --clear "$env_dir"
  "$env_dir/bin/python" -m pip install --no-input --require-hashes -r "$lock"
  "$env_dir/bin/python" -m pip check
  touch "$env_dir/.installed"
fi

ln -s "$env_dir" "$stage/venv"
mv -Tf -- "$stage/venv" "$root/venv"
