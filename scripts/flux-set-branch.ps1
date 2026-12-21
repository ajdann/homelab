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

# Passing inline JSON to `kubectl patch -p` breaks on Windows PowerShell (the shell mangles the quotes, giving
# "invalid character 's' looking for beginning of object key string"). Write the patch to a temp file and use
# --patch-file so the JSON reaches kubectl intact on every platform.
$branchJson = ($Branch -replace '\\', '\\\\' -replace '"', '\"')
$patch = '{"spec":{"ref":{"branch":"' + $branchJson + '"}}}'
$patchFile = Join-Path ([System.IO.Path]::GetTempPath()) ("flux-set-branch-{0}.json" -f ([System.Guid]::NewGuid().ToString('N')))
try {
    [System.IO.File]::WriteAllText($patchFile, $patch)
    & kubectl --kubeconfig $Kubeconfig patch gitrepository homelab-repo -n flux-system --type merge --patch-file $patchFile
}
finally {
    Remove-Item -LiteralPath $patchFile -ErrorAction SilentlyContinue
}
$ts = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
& kubectl --kubeconfig $Kubeconfig annotate gitrepository homelab-repo -n flux-system `
    "reconcile.fluxcd.io/requestedAt=$ts" --overwrite

Write-Host "Flux GitRepository homelab-repo -> branch: $Branch"
& kubectl --kubeconfig $Kubeconfig get gitrepository homelab-repo -n flux-system
