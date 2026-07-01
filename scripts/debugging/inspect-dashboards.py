import json, glob, os

base = "/mnt/d/work/homelab/kubernetes/infrastructure/loki-stack/base/dashboards"
for f in ["cilium-agent.json", "cilium-operator.json", "hubble.json"]:
    p = os.path.join(base, f)
    d = json.load(open(p))
    inputs = d.get("__inputs", [])
    tvars = [(t.get("name"), t.get("type"), (t.get("query") if isinstance(t.get("query"), str) else t.get("query", {}).get("query") if isinstance(t.get("query"), dict) else None)) for t in d.get("templating", {}).get("list", [])]
    raw = open(p).read()
    print("===", f, "===")
    print("  __inputs:", [(i.get("name"), i.get("pluginId")) for i in inputs])
    print("  templating:", tvars)
    print("  has ${DS_PROMETHEUS}:", "${DS_PROMETHEUS}" in raw)
    print("  count \"datasource\": \"${datasource}\":", raw.count('"${datasource}"'))
