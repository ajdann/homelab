# Homepage DAST baseline

This manual OWASP ZAP plan crawls `https://homepage.home.lab` through the Envoy Gateway for up to one minute and passively checks the responses. It uses no credentials or form submission. The traditional spider may miss routes rendered only by JavaScript.

Run from PowerShell at the repository root once the local cluster is ready. The Docker container needs to resolve the Homepage hostname and reach Envoy on HTTPS. If Docker cannot resolve the private hostname, add `--add-host "homepage.home.lab:<gateway-ip>"` before the image argument, using the IP that serves Envoy HTTPS. Keep the hostname in the URL so Envoy selects the Homepage route. Confirm the gateway and local CA separately using [the certificate guide](../../docs/certificates.md).

```powershell
$zapPlan = (Resolve-Path security/zap/homepage-baseline.yaml).Path
$zapReports = (New-Item -ItemType Directory -Force artifacts/zap).FullName
$zapImage = 'ghcr.io/zaproxy/zaproxy@sha256:d0fa70b1d435b883ed66ab97f8b50a5406dc75e9fbaeef80a8884293c8f9437c'

docker run --rm `
  --cap-drop ALL --security-opt no-new-privileges `
  --mount "type=bind,source=$zapPlan,target=/zap/homepage-baseline.yaml,readonly" `
  --mount "type=bind,source=$zapReports,target=/zap/reports" `
  $zapImage zap.sh -cmd -autorun /zap/homepage-baseline.yaml
```

The first run should confirm that ZAP reached Homepage and that the report contains the expected site. Reports are written locally under `artifacts/zap/` and may contain private URLs. Review and redact before sharing. ZAP's CLI distinguishes plan errors and warnings from a successful run.

[ZAP Automation Framework](https://www.zaproxy.org/docs/automate/automation-framework/)

The same run writes HTML and traditional JSON. Use the [private import](../evidence/README.md) for a severity summary after checking coverage.
