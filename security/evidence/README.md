# Private evidence imports

Run on the trusted operator workstation. This is a point-in-time import. No
cluster credentials go to GitHub or ZAP. Preview the allowlisted fields
first. Keep reports outside the checkout or under ignored local paths.

```powershell
python security/evidence/publish.py zap artifacts/zap/homepage-baseline.json
python security/evidence/publish.py image <extracted-image-security-directory>
```

Use the [Homepage plan](../zap/README.md) after verifying the target and response.
An empty alert list alone cannot establish scan coverage. Image inputs are the
three files from a single trusted dev Actions bundle. Verify the revision and
digest against the intended workload. File modification time may reflect extraction.
Counts are alert types, vulnerability occurrences and top-level SBOM entries.

To publish, use a private workstation with no untrusted local users. Check
the kube context and run the following in another terminal. This temporary
administrative forward grants local access to the entire Loki API. Keep
Grafana private. A Grafana Viewer can still query the data source.

```powershell
kubectl -n monitoring port-forward --address 127.0.0.1 service/loki 13100:3100
```

Repeat the preview with `--send` before the subcommand. Compare the entry in
`{job="security-import"}` with the source, then close the port forward. The timestamp
is import time. Repeating a command records another snapshot. Never sum repeated
imports as independent events. Stop importing to roll back. Existing entries age
out under Loki retention. Verify delivery in the final private exercise.
