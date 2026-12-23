"""Validate the actual dashboard expression using synthetic Prometheus samples."""
import json
from pathlib import Path
import subprocess
import tempfile

root = Path("kubernetes/infrastructure/loki-stack/base/dashboards")
board = json.loads((root / "security-cockpit.json").read_bytes())
panels = {p["id"]: p for p in board["panels"]}
if board["uid"] != "homelab-security-cockpit" or len(panels) != len(board["panels"]):
    raise SystemExit("Unexpected dashboard identity or duplicate panels")
for link in ("security-posture", "security-flow-map"):
    uid = json.loads((root / (link + ".json")).read_bytes())["uid"]
    if "/d/" + uid not in panels[201]["options"]["content"]:
        raise SystemExit("Broken dashboard link")
defaults = panels[200]["fieldConfig"]["defaults"]
if defaults["thresholds"]["steps"][-1]["value"] != 2100:
    raise SystemExit("Review freshness threshold and boundary sample")
query = panels[200]["targets"][0]["expr"]
cases = []
for timestamp, suspended, value in [(2700, 0, 900), (1500, 0, 2100), (None, None, -2), (2700, 1, -1)]:
    series = []
    for metric, sample in [('kube_cronjob_status_last_successful_time{namespace="security-posture",cronjob="posture-collector"}', timestamp),
                           ('kube_cronjob_spec_suspend{namespace="security-posture",cronjob="posture-collector"}', suspended)]:
        if sample is not None:
            series.append({"series": metric, "values": f"{sample}+0x60"})
    cases.append({"interval": "1m", "input_series": series, "promql_expr_test": [
        {"expr": query, "eval_time": "60m", "exp_samples": [{"labels": "{}", "value": value}]}]})
if __name__ == "__main__":
    import sys
    if "--promql" in sys.argv:
        with tempfile.TemporaryDirectory() as folder:
            file = Path(folder) / "samples.yml"
            file.write_text(json.dumps({"tests": cases}))
            subprocess.run(["promtool", "test", "rules", str(file)], check=True)
    print("Dashboard references and thresholds checked")
