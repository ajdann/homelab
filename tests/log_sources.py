"""Reject drift between staged Alloy file targets and active Promtail sources."""
from pathlib import Path
import re

import yaml

config = Path("examples/logging/host.alloy").read_text()
helm = yaml.safe_load(Path("kubernetes/infrastructure/loki-stack/base/helm-release.yaml").read_bytes())
promtail = helm["spec"]["values"]["promtail"]
scrapes = yaml.safe_load(promtail["config"]["snippets"]["extraScrapeConfigs"])
live = [entry["labels"] for job in scrapes for entry in job["static_configs"]]
staged = re.findall(r'\{job = "([^"]+)", __path__ = "([^"]+)"\}', config)
if (len(live) != len(staged) or len(set(staged)) != 4
        or sorted((s["job"], s["__path__"]) for s in live) != sorted(staged)):
    raise SystemExit("Check duplicate or missing host targets")
print("Promtail and Alloy host job/path pairs agree")
