# Private evidence imports

Run on the trusted operator workstation. This is a point-in-time import. No
cluster credentials go to GitHub, Wazuh or ZAP. Preview the allowlisted fields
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

For the optional [Wazuh VM](../../infra/vagrant/wazuh/README.md), forward only
the indexer to the operator's loopback over an authenticated SSH session.
Verify the guest host key first. Use the indexer's actual listening address on
the guest, a verified CA and an account with read access only to
`wazuh-findings-v5-*`. Never copy its admin certificate or private key.

```powershell
ssh -N -o ExitOnForwardFailure=yes -L 127.0.0.1:19200:127.0.0.1:9200 -p 22023 <operator>@127.0.0.1
python security/evidence/publish.py wazuh --server <indexer-certificate-name> --ca <ca-file> --user <reader>
```

The [Wazuh 5 query](https://documentation.wazuh.com/current/user-manual/indexer-api/use-case.html)
counts findings indexed over the preceding hour. No documents are fetched.
A zero count is inconclusive without agent and detector health.

To publish, use a private workstation with no untrusted local users. Check
the kube context and run the following in another terminal. This temporary
administrative forward grants local access to the entire Loki API. Keep
Grafana private. A Grafana Viewer can still query the data source.

```powershell
kubectl -n monitoring port-forward --address 127.0.0.1 service/loki 13100:3100
```

Repeat the preview with `--send` before the subcommand. Compare the entry in
`{job="security-import"}` with the source, then close both tunnels. The timestamp
is import time. Repeating a command records another snapshot. Never sum repeated
imports as independent events. Stop importing to roll back. Existing entries age
out under Loki retention. Verify all transports in the final private exercise.
