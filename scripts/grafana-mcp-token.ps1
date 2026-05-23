# Create Grafana service account token for Cursor MCP; update .cursor/mcp.env
# Requires: kubectl, cluster access (secrets/kubeconfig-tailscale), Grafana pod running
# See .cursor/MCP.md

$ErrorActionPreference = 'Stop'
$RepoRoot = Resolve-Path (Join-Path $PSScriptRoot '..')
$Kubeconfig = if ($env:KUBECONFIG) { $env:KUBECONFIG } else { Join-Path $RepoRoot 'secrets/kubeconfig-tailscale' }
$McpEnv = Join-Path $RepoRoot '.cursor/mcp.env'
$Namespace = 'monitoring'
$SecretName = 'loki-stack-grafana'
$ServiceName = 'loki-stack-grafana'
$LocalPort = 13030
$SaName = 'cursor-mcp'
$TokenName = "cursor-mcp-$(Get-Date -Format 'yyyyMMddHHmmss')"

if (-not (Test-Path $Kubeconfig)) {
    Write-Error "Kubeconfig not found: $Kubeconfig. Run: make kubeconfig-tailscale"
}

$kubectl = @('kubectl', '--kubeconfig', $Kubeconfig)

Write-Host "Reading Grafana admin credentials from secret/$SecretName ..."
$adminUser = (& $kubectl get secret $SecretName -n $Namespace -o jsonpath='{.data.admin-user}' 2>$null)
if (-not $adminUser) { $adminUser = 'YWRtaW4=' } # admin
$adminPass = & $kubectl get secret $SecretName -n $Namespace -o jsonpath='{.data.admin-password}'
if (-not $adminPass) {
    Write-Error "Secret $SecretName not found in $Namespace. Is Grafana deployed?"
}
$adminUser = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($adminUser))
$adminPass = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($adminPass))

$pfJob = Start-Job -ScriptBlock {
    param($K, $Ns, $Svc, $Port)
    & kubectl --kubeconfig $K port-forward -n $Ns "svc/$Svc" "${Port}:80" 2>&1
} -ArgumentList $Kubeconfig, $Namespace, $ServiceName, $LocalPort

Start-Sleep -Seconds 3
try {
    $baseUri = "http://127.0.0.1:${LocalPort}"
    $cred = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("${adminUser}:${adminPass}"))
    $headers = @{
        Authorization = "Basic $cred"
        Accept        = 'application/json'
    }

    Write-Host "Checking Grafana API ..."
    $null = Invoke-RestMethod -Uri "$baseUri/api/org" -Headers $headers -Method Get

    $search = Invoke-RestMethod -Uri "$baseUri/api/serviceaccounts/search?query=$SaName" -Headers $headers -Method Get
    $sa = $search.serviceAccounts | Where-Object { $_.name -eq $SaName } | Select-Object -First 1
    if (-not $sa) {
        Write-Host "Creating service account $SaName ..."
        $body = @{ name = $SaName; role = 'Viewer'; isDisabled = $false } | ConvertTo-Json
        $sa = Invoke-RestMethod -Uri "$baseUri/api/serviceaccounts" -Headers $headers -Method Post -Body $body -ContentType 'application/json'
    } else {
        Write-Host "Reusing service account $SaName (id=$($sa.id)) ..."
        $sa = @{ id = $sa.id }
    }

    Write-Host "Creating token $TokenName ..."
    $tokenBody = @{ name = $TokenName; secondsToLive = 0 } | ConvertTo-Json
    $token = Invoke-RestMethod -Uri "$baseUri/api/serviceaccounts/$($sa.id)/tokens" -Headers $headers -Method Post -Body $tokenBody -ContentType 'application/json'
    $key = $token.key
    if (-not $key) { Write-Error 'Grafana did not return a token key' }

    # Optional: set GRAFANA_URL from secrets/.env TAILSCALE_DOMAIN
    $envFile = Join-Path $RepoRoot 'secrets/.env'
    $grafanaUrl = $null
    if (Test-Path $envFile) {
        $line = Get-Content $envFile | Where-Object { $_ -match '^\s*TAILSCALE_DOMAIN\s*=' } | Select-Object -First 1
        if ($line -match '=\s*(.+)') {
            $domain = $Matches[1].Trim().Trim('"').Trim("'")
            $grafanaUrl = "https://grafana.$domain"
        }
    }

    if (-not (Test-Path $McpEnv)) {
        Copy-Item (Join-Path $RepoRoot '.cursor/mcp.env.example') $McpEnv
    }
    $lines = Get-Content $McpEnv
    $out = foreach ($line in $lines) {
        if ($line -match '^\s*GRAFANA_SERVICE_ACCOUNT_TOKEN\s*=') {
            "GRAFANA_SERVICE_ACCOUNT_TOKEN=$key"
        } elseif ($grafanaUrl -and $line -match '^\s*GRAFANA_URL\s*=') {
            "GRAFANA_URL=$grafanaUrl"
        } else { $line }
    }
    if (-not ($out -match '^\s*GRAFANA_SERVICE_ACCOUNT_TOKEN\s*=')) {
        $out += "GRAFANA_SERVICE_ACCOUNT_TOKEN=$key"
    }
    if ($grafanaUrl -and -not ($out -match '^\s*GRAFANA_URL\s*=')) {
        $out += "GRAFANA_URL=$grafanaUrl"
    }
    Set-Content -Path $McpEnv -Value $out -Encoding utf8

    Write-Host "Updated $McpEnv (token not printed). Reload Cursor MCP."
} finally {
    Stop-Job $pfJob -ErrorAction SilentlyContinue
    Remove-Job $pfJob -Force -ErrorAction SilentlyContinue
}
