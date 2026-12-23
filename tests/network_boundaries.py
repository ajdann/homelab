"""Read only local manifests. Never print rendered secrets."""
from pathlib import Path
import subprocess

import yaml


def require(condition, label):
    if not condition:
        raise SystemExit(f"Review network boundary: {label}")


def render(path):
    output = subprocess.check_output(["kustomize", "build", "kubernetes/" + path])
    return {(r["kind"], r["metadata"].get("namespace"), r["metadata"]["name"]): r["spec"]
            for r in yaml.safe_load_all(output) if r and r["kind"].endswith("NetworkPolicy")}


def port(number, proto="TCP"):
    return {"port": str(number), "protocol": proto}


defaults = yaml.safe_load(Path("infra/ansible/roles/host_firewall/defaults/main.yaml").read_bytes())
require(defaults["host_firewall_enable"] is True, "backstop")
for proto, number in [("tcp", 22), ("udp", 41641)]:
    require(defaults["host_firewall_allow_" + proto] == [number]
            and not defaults["host_firewall_extra_allow_" + proto], proto)
host = render("infrastructure/cilium/overlays/dev")["CiliumClusterwideNetworkPolicy", None, "host-firewall"]
require(host["enableDefaultDeny"] == {"ingress": True, "egress": False}, "host direction")
require(host["nodeSelector"] == {"matchLabels": {}}, "node scope")
require([r for r in host["ingress"] if "toPorts" in r] == [
    {"toPorts": [{"ports": [port(22)]}]}, {"toPorts": [{"ports": [port(41641, "UDP")]}]}
], "host ports")
require(len(host["ingress"]) == 3 and set(host["ingress"][0]["fromEntities"]) ==
        {"cluster", "health", "remote-node", "kube-apiserver"}, "host identities")

apps = render("apps/overlays/dev")
incoming, outgoing = [apps["CiliumNetworkPolicy", "dex", "dex-" + d] for d in ("ingress", "egress")]
require(incoming["endpointSelector"] == outgoing["endpointSelector"] == {}, "Dex coverage")
ns = "k8s:io.kubernetes.pod.namespace"
allowed = [{"fromEndpoints": [{"matchLabels": {ns: name}}]} for name in
           ("envoy-gateway-system", "monitoring", "blackbox-exporter")]
allowed.append({"fromEntities": ["host", "remote-node", "kube-apiserver"]})
for rule in allowed:
    rule["toPorts"] = [{"ports": [port(5556)]}]
require(len(incoming["ingress"]) == len(allowed) and
        all(r in incoming["ingress"] for r in allowed), "Dex ingress")
require(outgoing["egress"] == [
    {"toEndpoints": [{"matchLabels": {ns: "kube-system", "k8s:k8s-app": "kube-dns"}}],
     "toPorts": [{"ports": [port(53, "UDP"), port(53)]}]},
    {"toEndpoints": [{}]},
], "Dex DNS and local traffic")
print("Host defaults, Cilium host ingress and Dex boundaries verified offline")
