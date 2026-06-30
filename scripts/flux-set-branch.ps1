# Point Flux GitRepository at a branch and trigger reconcile (live cluster switch).
# Step 2 of git-workflow: required after editing gitrepository.yaml — see .cursor/rules/git-workflow.mdc
param(
    [Parameter(Mandatory = $true)]
    [string]$Branch
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Resolve-Path (Join-Path $PSScriptRoot '..')
$Kubeconfig = if ($env:KUBECONFIG) { $env:KUBECONFIG } else { Join-Path $RepoRoot 'secrets/kubeconfig-tailscale' }

if (-not (Test-Path $Kubeconfig)) {
    Write-Error "Kubeconfig not found: $Kubeconfig. Run: make kubeconfig-tailscale"
}

# ConvertTo-Json breaks kubectl patch on Windows (unquoted keys). Use literal JSON.
$patch = '{"spec":{"ref":{"branch":"' + ($Branch -replace '\\', '\\\\' -replace '"', '\"') + '"}}}'
& kubectl --kubeconfig $Kubeconfig patch gitrepository homelab-repo -n flux-system --type merge -p $patch
$ts = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
& kubectl --kubeconfig $Kubeconfig annotate gitrepository homelab-repo -n flux-system `
    "reconcile.fluxcd.io/requestedAt=$ts" --overwrite

Write-Host "Flux GitRepository homelab-repo -> branch: $Branch"
& kubectl --kubeconfig $Kubeconfig get gitrepository homelab-repo -n flux-system
