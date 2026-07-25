#!/usr/bin/env python3
"""Minimal stdlib-only nftables exporter for named counters.

Managed by the Ansible role nftables_exporter. Serves Prometheus metrics on /metrics
derived from `nft -j list ruleset` (named counter objects only). No third-party deps.
"""
import json
import os
import subprocess
from http.server import BaseHTTPRequestHandler, HTTPServer

NFT_BIN = os.environ.get("NFT_BIN", "/usr/sbin/nft")
LISTEN_ADDR = os.environ.get("NFT_EXPORTER_ADDR", "0.0.0.0")
LISTEN_PORT = int(os.environ.get("NFT_EXPORTER_PORT", "9630"))


def _esc(value):
    return str(value).replace("\\", "\\\\").replace('"', '\\"')


def collect():
    out = [
        "# HELP nftables_up 1 if the nftables ruleset was read successfully",
        "# TYPE nftables_up gauge",
    ]
    ok = 1
    counters = []
    try:
        res = subprocess.run(
            [NFT_BIN, "-j", "list", "ruleset"],
            capture_output=True, text=True, timeout=10, check=True,
        )
        data = json.loads(res.stdout)
        for item in data.get("nftables", []):
            counter = item.get("counter")
            if counter and "name" in counter:
                counters.append(counter)
    except Exception:
        ok = 0
    out.append("nftables_up %d" % ok)
    out.append("# HELP nftables_counter_packets_total Packets matched by a named nftables counter")
    out.append("# TYPE nftables_counter_packets_total counter")
    out.append("# HELP nftables_counter_bytes_total Bytes matched by a named nftables counter")
    out.append("# TYPE nftables_counter_bytes_total counter")
    for counter in counters:
        labels = 'name="%s",table="%s",family="%s"' % (
            _esc(counter.get("name")),
            _esc(counter.get("table")),
            _esc(counter.get("family")),
        )
        out.append("nftables_counter_packets_total{%s} %d" % (labels, int(counter.get("packets", 0))))
        out.append("nftables_counter_bytes_total{%s} %d" % (labels, int(counter.get("bytes", 0))))
    return "\n".join(out) + "\n"


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.rstrip("/") in ("/metrics", ""):
            try:
                body = collect().encode()
            except Exception:
                body = b"nftables_up 0\n"
            self.send_response(200)
            self.send_header("Content-Type", "text/plain; version=0.0.4; charset=utf-8")
            self.end_headers()
            self.wfile.write(body)
        else:
            self.send_response(404)
            self.end_headers()

    def log_message(self, *args):
        return


if __name__ == "__main__":
    HTTPServer((LISTEN_ADDR, LISTEN_PORT), Handler).serve_forever()
