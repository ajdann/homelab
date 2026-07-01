import json, os
base = "/mnt/d/work/homelab/kubernetes/infrastructure/loki-stack/base/dashboards"
for f in ["cilium-agent.json", "cilium-operator.json", "hubble.json"]:
    d = json.load(open(os.path.join(base, f)))
    print("=====", f, "=====")
    for t in d.get("templating", {}).get("list", []):
        cur = t.get("current", {})
        q = t.get("query")
        if isinstance(q, dict):
            q = q.get("query")
        print("  var:", t.get("name"), "| type:", t.get("type"), "| query:", q, "| current:", cur.get("text") if isinstance(cur, dict) else cur)
    # sample first 3 panel target exprs + their datasource field
    def panels(ps):
        for p in ps:
            yield p
            for sp in p.get("panels", []) or []:
                yield sp
    n = 0
    for p in panels(d.get("panels", [])):
        ds = p.get("datasource")
        for tg in p.get("targets", []) or []:
            print("  panel-ds:", ds, "| target-ds:", tg.get("datasource"), "| expr:", (tg.get("expr") or "")[:90])
            n += 1
            if n >= 4:
                break
        if n >= 4:
            break
