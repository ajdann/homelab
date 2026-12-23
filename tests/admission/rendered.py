"""Check enforcement in rendered dev without emitting rendered data."""
import sys
import yaml

system = {"kube-system", "kube-public", "kube-node-lease", "tailscale"}
expected = {
    "podsecurity-subrule-baseline": system | {"kured"},
    "prevent-privileged-containers": system | {"kured", "flux-system", "kyverno"},
    "require-security-context": system | {"flux-system", "kyverno"},
}
for resource in yaml.safe_load_all(sys.stdin):
    if not resource or resource["kind"] != "ClusterPolicy":
        continue
    name = resource["metadata"]["name"]
    if name not in expected:
        continue
    spec = resource["spec"]
    rule, = spec["rules"]
    exclusion, = rule["exclude"]["any"]
    if (spec["validationFailureAction"] != "Enforce"
            or spec.get("validationFailureActionOverrides")
            or rule["validate"].get("failureAction", "Enforce") != "Enforce"
            or set(exclusion["resources"]["namespaces"]) != expected[name]
            or set(exclusion["resources"]) != {"namespaces"}):
        sys.exit(f"Unexpected mode or scope: {name}")
    del expected[name]
if expected:
    sys.exit(f"Missing policies: {sorted(expected)}")
