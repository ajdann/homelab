"""Render active Flux entry points locally. No contact with a cluster."""
from pathlib import Path
import subprocess
import tempfile

import yaml

root = Path("kubernetes/clusters/homelab")
paths = set()
for file in (root / "flux-system").glob("*.yaml"):
    for doc in yaml.safe_load_all(file.read_bytes()):
        if doc and doc["kind"] == "Kustomization" and "spec" in doc:
            paths.add(doc["spec"]["path"].removeprefix("./"))
expected = {str(root).replace("\\", "/")} | {
    "kubernetes/infrastructure/" + name for name in
    ("kyverno/operator", "kyverno/policies", "cilium/overlays/dev",
     "tailscale/cluster", "tailscale/overlays/dev")}
if paths != expected:
    raise SystemExit("Review changed Flux dependency set")

apps = yaml.safe_load(Path("kubernetes/apps/overlays/dev/kustomization.yaml").read_bytes())
if set(apps["resources"]) != {f"../../{app}/overlays/dev" for app in ("dex", "homepage", "immich")}:
    raise SystemExit("Review enabled apps before local reconciliation")
def render(path):
    # Two Flux targets list sibling files. Project just their explicit inputs
    # into a disposable root so Kustomize's file restrictions stay enabled.
    if not path.endswith(("/operator", "/tailscale/cluster")):
        return subprocess.check_output(["kustomize", "build", path])
    folder = Path(path)
    spec = yaml.safe_load((folder / "kustomization.yaml").read_bytes())
    if set(spec) != {"apiVersion", "kind", "resources"}:
        raise SystemExit("Review new Flux transformations")
    with tempfile.TemporaryDirectory() as temp:
        root_dir = Path(temp)
        names = []
        for item in spec["resources"]:
            source = (folder / item).resolve(strict=True)
            if not source.is_relative_to(folder.parent.resolve()) or source.suffix != ".yaml":
                raise SystemExit("Unexpected component input")
            if source.name in names:
                raise SystemExit("Duplicate filename")
            names.append(source.name)
            (root_dir / source.name).write_bytes(source.read_bytes())
        spec["resources"] = names
        (root_dir / "kustomization.yaml").write_text(yaml.safe_dump(spec))
        return subprocess.check_output(["kustomize", "build", temp])


for path in sorted(paths):
    raw = render(path)
    objects = [r for r in yaml.safe_load_all(raw) if r]
    if not objects:
        raise SystemExit("Empty render: " + path)
    print(path, len(objects), "objects")
    for obj in objects:
        meta = obj["metadata"]
        if meta.get("namespace") in {"nextcloud", "seafile", "gitea", "hermes"}:
            raise SystemExit("Unexpected resource in paused namespace")
        if obj["kind"] == "HelmRelease":
            print("  release", meta["name"])
