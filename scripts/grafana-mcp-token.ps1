# Create Grafana service account token for Cursor MCP; update .cursor/mcp.env
# Uses kubectl exec + curl inside the Grafana pod (works on Windows; no port-forward).
# Requires auth.basic enabled on Grafana (API only; OAuth-only UI is fine).

$ErrorActionPreference = 'Stop'
$RepoRoot = Resolve-Path (Join-Path $PSScriptRoot '..')
$Kubeconfig = if ($env:KUBECONFIG) { $env:KUBECONFIG } else { Join-Path $RepoRoot 'secrets/kubeconfig-tailscale' }
$McpEnv = Join-Path $RepoRoot '.cursor/mcp.env'
$Namespace = 'monitoring'
$SecretName = 'loki-stack-grafana'
$DeployName = 'loki-stack-grafana'
$SaName = 'cursor-mcp'
$TokenName = "cursor-mcp-$(Get-Date -Format 'yyyyMMddHHmmss')"

if (-not (Test-Path $Kubeconfig)) {
    Write-Error "Kubeconfig not found: $Kubeconfig. Run: make kubeconfig-tailscale"
}

function Invoke-Kubectl {
    $argList = @('--kubeconfig', $Kubeconfig) + $args
    & kubectl @argList
}

function Invoke-GrafanaCurl {
    param([string]$CurlArgs)
    $escapedUser = $adminUser -replace "'", "'\\''"
    $escapedPass = $adminPass -replace "'", "'\\''"
    $cmd = "curl -sS -u '${escapedUser}:${escapedPass}' $CurlArgs"
    $out = Invoke-Kubectl exec -n $Namespace "deploy/$DeployName" -c grafana -- sh -c $cmd 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Grafana API failed: $out" }
    return ($out | Out-String).Trim()
}

Write-Host "Reading Grafana admin credentials from secret/$SecretName ..."
$adminUserB64 = Invoke-Kubectl get secret $SecretName -n $Namespace -o jsonpath='{.data.admin-user}' 2>$null
if (-not $adminUserB64) { $adminUserB64 = 'YWRtaW4=' }
$adminPassB64 = Invoke-Kubectl get secret $SecretName -n $Namespace -o jsonpath='{.data.admin-password}'
if (-not $adminPassB64) {
    Write-Error "Secret $SecretName not found. Is Grafana deployed?"
}
$adminUser = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($adminUserB64))
$adminPass = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($adminPassB64))

Write-Host "Checking Grafana API via pod exec ..."
try {
    $null = Invoke-GrafanaCurl "http://127.0.0.1:3000/api/org"
} catch {
    throw @"
Grafana admin API failed. Ensure auth.basic.enabled=true on loki-stack Grafana.
Flux: commit helm-release.yaml change and reconcile, or merge-patch auth.basic enabled.
Manual fallback: Grafana UI (Authentik) -> Service accounts -> $SaName -> Add token -> .cursor/mcp.env
"@
}

Write-Host "Finding or creating service account $SaName ..."
$searchJson = Invoke-GrafanaCurl "http://127.0.0.1:3000/api/serviceaccounts/search?query=$SaName"
$search = $searchJson | ConvertFrom-Json
$sa = $search.serviceAccounts | Where-Object { $_.name -eq $SaName } | Select-Object -First 1
if (-not $sa) {
    $body = '{"name":"' + $SaName + '","role":"Viewer","isDisabled":false}'
    $createJson = Invoke-GrafanaCurl "-X POST -H 'Content-Type: application/json' -d '$body' http://127.0.0.1:3000/api/serviceaccounts"
    $sa = $createJson | ConvertFrom-Json
} else {
    Write-Host "Reusing service account $SaName (id=$($sa.id)) ..."
}

Write-Host "Creating token $TokenName ..."
$tokenBody = "{`"name`":`"$TokenName`",`"secondsToLive`":0}"
$tokenJson = Invoke-GrafanaCurl "-X POST -H 'Content-Type: application/json' -d '$tokenBody' http://127.0.0.1:3000/api/serviceaccounts/$($sa.id)/tokens"
$token = $tokenJson | ConvertFrom-Json
$key = $token.key
if (-not $key) { Write-Error 'Grafana did not return a token key' }

$grafanaUrl = 'https://grafana.example.ts.net'
$envFile = Join-Path $RepoRoot 'secrets/.env'
if (Test-Path $envFile) {
    $line = Get-Content $envFile | Where-Object { $_ -match '^\s*TAILSCALE_DOMAIN\s*=' } | Select-Object -First 1
    if ($line -match '=\s*(.+)') {
        $domain = $Matches[1].Trim().Trim('"').Trim("'")
        if ($domain -and $domain -ne 'example.ts.net') { $grafanaUrl = "https://grafana.$domain" }
    }
}

if (-not (Test-Path $McpEnv)) {
    Copy-Item (Join-Path $RepoRoot '.cursor/mcp.env.example') $McpEnv
}
$out = foreach ($line in (Get-Content $McpEnv)) {
    if ($line -match '^\s*GRAFANA_SERVICE_ACCOUNT_TOKEN\s*=') { "GRAFANA_SERVICE_ACCOUNT_TOKEN=$key" }
    elseif ($line -match '^\s*GRAFANA_URL\s*=') { "GRAFANA_URL=$grafanaUrl" }
    else { $line }
}
if (-not ($out -match '^\s*GRAFANA_SERVICE_ACCOUNT_TOKEN\s*=')) { $out += "GRAFANA_SERVICE_ACCOUNT_TOKEN=$key" }
$utf8NoBom = New-Object System.Text.UTF8Encoding $false
[System.IO.File]::WriteAllLines($McpEnv, $out, $utf8NoBom)

Write-Host "Updated $McpEnv (token not printed). Reload Cursor (Developer: Reload Window)."
