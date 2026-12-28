"""Import private operator evidence. Preview by default. Connections stay on loopback."""
import argparse
from collections import Counter
from datetime import datetime, timezone
import getpass
import http.client
import json
from pathlib import Path
import re
import socket
import ssl
import time
from base64 import b64encode


def report(path):
    if path.stat().st_size > 64 * 1024 * 1024:
        raise ValueError("Report exceeds 64 MiB")
    return json.loads(path.read_bytes())


def zap(path):
    data = report(path)
    site, = data["site"]
    if not isinstance(site["alerts"], list):
        raise ValueError("Missing ZAP alerts")
    if site["@name"].rstrip("/") not in ("https://homepage.home.lab", "https://homepage.home.lab:443"):
        raise ValueError("Expected only the Homepage baseline")
    counts = Counter(int(alert["riskcode"]) for alert in site["alerts"])
    if counts.keys() - {0, 1, 2, 3}:
        raise ValueError("Unknown ZAP severity")
    return dict(source="zap", app="homepage", high=counts[3], medium=counts[2],
                low=counts[1], info=counts[0], report_mtime=mtime(path))


def mtime(path):
    return datetime.fromtimestamp(path.stat().st_mtime, timezone.utc).isoformat()


def image(folder):
    pinned = (folder / "image.txt").read_text(encoding="ascii").strip()
    match = re.fullmatch(r"ghcr\.io/(gethomepage/homepage|dexidp/dex)@(sha256:[a-f0-9]{64})", pinned)
    if not match:
        raise ValueError("Unsupported image")
    scan = report(folder / "vulnerabilities.json")
    bom = report(folder / "sbom.cdx.json")
    if scan["ArtifactName"] != pinned or bom["bomFormat"] != "CycloneDX" or bom["metadata"]["component"]["name"] != pinned:
        raise ValueError("Expected matching scan and CycloneDX image references")
    if not scan["Results"] or not bom["components"]:
        raise ValueError("Empty image report")
    counts = Counter(v["Severity"] for result in scan["Results"] for v in result.get("Vulnerabilities", []))
    return dict(source="image", app=match[1].split("/")[-1], digest=match[2],
                critical=counts["CRITICAL"], high=counts["HIGH"], components=len(bom["components"]),
                report_mtime=mtime(folder / "vulnerabilities.json"))


class Tunnel(http.client.HTTPSConnection):
    """Use the indexer SAN for TLS and the operator's SSH forward for transport."""

    def connect(self):
        with socket.create_connection(("127.0.0.1", 19200), timeout=10) as raw:
            self.sock = self._context.wrap_socket(raw, server_hostname=self.host)


def wazuh(args):
    query = {"size": 0, "track_total_hits": True,
             "query": {"range": {"@timestamp": {"gte": "now-1h", "lt": "now"}}}}
    conn = Tunnel(args.server, context=ssl.create_default_context(cafile=args.ca), timeout=10)
    password = getpass.getpass("Read-only Wazuh indexer password: ")
    auth = b64encode(f"{args.user}:{password}".encode()).decode()
    try:
        conn.request("POST", "/wazuh-findings-v5-*/_search?allow_no_indices=false",
                     json.dumps(query), {"Content-Type": "application/json", "Authorization": "Basic " + auth})
        response = conn.getresponse()
        if response.status != 200:
            raise ValueError(f"Indexer HTTP {response.status}")
        result = json.loads(response.read(65536))
    finally:
        conn.close()
    shards, total = result["_shards"], result["hits"]["total"]
    if result["timed_out"] or shards["failed"] or not shards["total"] or total["relation"] != "eq":
        raise ValueError("Incomplete Wazuh result")
    return dict(source="wazuh", findings_1h=int(total["value"]))


def publish(summary, send):
    line = json.dumps(summary, separators=(",", ":"))
    if not send:
        print(line)
        return
    payload = {"streams": [{"stream": {"job": "security-import", "collector": summary["source"]},
                            "values": [[str(time.time_ns()), line]]}]}
    conn = http.client.HTTPConnection("127.0.0.1", 13100, timeout=5)
    try:
        conn.request("POST", "/loki/api/v1/push", json.dumps(payload), {"Content-Type": "application/json"})
        status = conn.getresponse().status
        if status != 204:
            raise ValueError(f"Loki HTTP {status}")
    finally:
        conn.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--send", action="store_true")
    commands = parser.add_subparsers(dest="command", required=True)
    for kind in ("zap", "image"):
        commands.add_parser(kind).add_argument("path", type=Path)
    siem = commands.add_parser("wazuh")
    siem.add_argument("--server", required=True, help="DNS name or IP on the indexer certificate")
    siem.add_argument("--ca", type=Path, required=True)
    siem.add_argument("--user", required=True)
    args = parser.parse_args()
    try:
        result = wazuh(args) if args.command == "wazuh" else {"zap": zap, "image": image}[args.command](args.path)
        publish(result, args.send)
    except (OSError, ValueError, KeyError, TypeError, AttributeError, http.client.HTTPException) as exc:
        raise SystemExit(f"Import failed ({type(exc).__name__}). Check input and local forwards.") from None
