"""Evaluate only grants introduced by the opt-in example."""
import subprocess

import yaml

role, binding = yaml.safe_load_all(subprocess.check_output(["kustomize", "build", "examples/access"]))
api = "rbac.authorization.k8s.io"
if role["kind"] != "Role" or binding["kind"] != "RoleBinding":
    raise SystemExit("Expected namespace-scoped RBAC")
for obj in (role, binding):
    if obj["metadata"]["namespace"] != "dex" or obj["metadata"]["name"] != "dex-status":
        raise SystemExit("Unexpected scope")
if binding["roleRef"] != {"apiGroup": api, "kind": "Role", "name": "dex-status"}:
    raise SystemExit("Unexpected reference")
group = "homelab-operators"
if binding["subjects"] != [{"kind": "Group", "apiGroup": api, "name": group}]:
    raise SystemExit("Unexpected subject")
if role["rules"] != [{"apiGroups": ["apps"], "resources": ["deployments/status"], "verbs": ["get"]}]:
    raise SystemExit("Operator permissions changed")


def permitted(subject, namespace, verb, resource):
    return (subject == binding["subjects"][0]["name"] and namespace == role["metadata"]["namespace"]
            and verb in role["rules"][0]["verbs"] and resource in role["rules"][0]["resources"])


for subject, scope, verb, resource, expected in [
    (group, "dex", "get", "deployments/status", True),
    ("portfolio", "dex", "get", "deployments/status", False),
    (group, "monitoring", "get", "deployments/status", False),
    (group, "dex", "patch", "deployments", False),
    (group, "dex", "get", "secrets", False),
    (group, "dex", "get", "pods/log", False),
    (group, "dex", "create", "pods/exec", False),
]:
    if permitted(subject, scope, verb, resource) != expected:
        raise SystemExit(f"Unexpected grant for {subject} {scope} {verb} {resource}")
print("Scoped access examples passed")
