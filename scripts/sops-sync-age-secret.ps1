# Push secrets/age.key to flux-system/sops-age on the cluster (existing installs).
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$AgeKey = Join-Path $Root "secrets\age.key"
$Kubeconfig = if ($env:KUBECONFIG) { $env:KUBECONFIG } else { Join-Path $Root "secrets\kubeconfig-tailscale" }

if (-not (Test-Path $AgeKey)) {
    Write-Error "Missing $AgeKey — run: make sops-setup"
}
if (-not (Test-Path $Kubeconfig)) {
    Write-Error "Missing kubeconfig at $Kubeconfig — run: make kubeconfig-tailscale"
}

kubectl --kubeconfig $Kubeconfig create namespace flux-system --dry-run=client -o yaml | kubectl --kubeconfig $Kubeconfig apply -f -
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$secretYaml = kubectl --kubeconfig $Kubeconfig create secret generic sops-age `
    --namespace flux-system `
    --from-file=age.agekey=$AgeKey `
    --dry-run=client -o yaml
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
$secretYaml | kubectl --kubeconfig $Kubeconfig label --local -f - app.kubernetes.io/managed-by=ansible --dry-run=client -o yaml |
    kubectl --kubeconfig $Kubeconfig apply -f -
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "Applied flux-system/sops-age"
