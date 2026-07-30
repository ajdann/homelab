#!/usr/bin/env bash
set -euo pipefail
curl -s https://helm.otterize.com/index.yaml | python3 -c '
import sys, yaml
d = yaml.safe_load(sys.stdin)
vs = [e["version"] for e in d["entries"].get("network-mapper", [])]
print("latest network-mapper chart versions:", vs[:8])
'
