# Create Grafana service account token for Cursor MCP; update .cursor/mcp.env
# Calls the API through a temporary loopback port-forward.
# Requires auth.basic enabled on Grafana (API only; OAuth-only UI is fine).

$ErrorActionPreference = 'Stop'
$RepoRoot = Resolve-Path (Join-Path $PSScriptRoot '..')
$Kubeconfig = if ($env:KUBECONFIG) { $env:KUBECONFIG } else { Join-Path $RepoRoot 'secrets/kubeconfig-tailscale' }
$McpEnv = Join-Path $RepoRoot '.cursor/mcp.env'
$Namespace = 'monitoring'
$SecretName = 'grafana'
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
    param(
        [string]$UrlPath,
        [ValidateSet('GET', 'POST')][string]$Method = 'GET',
        [string]$BodyJson
    )
    $request = @{
        Uri = "http://127.0.0.1:${localPort}$UrlPath"
        Method = $Method
        Headers = @{ Authorization = "Basic $adminAuth" }
        TimeoutSec = 20
        MaximumRedirection = 0
    }
    if ($Method -eq 'POST' -and $BodyJson) {
        $request.ContentType = 'application/json'
        $request.Body = $BodyJson
    }
    return (Invoke-WebRequest @request -UseBasicParsing).Content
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

$adminAuth = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("${adminUser}:$adminPass"))
$forwardLog = New-TemporaryFile
$forwardErr = New-TemporaryFile
$forward = $null
try {
    $kubectl = Get-Command kubectl -CommandType Application -ErrorAction Stop
    $forwardArgs = @('--kubeconfig', ('"{0}"' -f $Kubeconfig), 'port-forward', '-n', $Namespace,
        'svc/grafana', '--address', '127.0.0.1', ':80')
    $forward = Start-Process -FilePath $kubectl.Source -ArgumentList $forwardArgs -WindowStyle Hidden `
        -RedirectStandardOutput $forwardLog.FullName -RedirectStandardError $forwardErr.FullName -PassThru
    $localPort = $null
    for ($attempt = 0; $attempt -lt 100 -and -not $forward.HasExited; $attempt++) {
        $line = Get-Content -LiteralPath $forwardLog.FullName -Raw
        if ($line -match 'Forwarding from 127\.0\.0\.1:(\d+) ->') {
            $localPort = $Matches[1]
            break
        }
        Start-Sleep -Milliseconds 200
    }
    if (-not $localPort) { throw 'Could not start the Grafana port-forward.' }
    Write-Host "Checking Grafana API through a local port-forward ..."
    $null = Invoke-GrafanaCurl '/api/org'

    Write-Host "Finding or creating service account $SaName ..."
    $searchJson = Invoke-GrafanaCurl "/api/serviceaccounts/search?query=$SaName"
    $search = $searchJson | ConvertFrom-Json
    $sa = $search.serviceAccounts | Where-Object { $_.name -eq $SaName } | Select-Object -First 1
    if (-not $sa) {
        $body = '{"name":"' + $SaName + '","role":"Viewer"}'
        $createJson = Invoke-GrafanaCurl '/api/serviceaccounts' -Method POST -BodyJson $body
        $sa = $createJson | ConvertFrom-Json
        if (-not $sa.id) { throw "Grafana service account create failed: $createJson" }
    } else {
        Write-Host "Reusing service account $SaName (id=$($sa.id)) ..."
    }

    Write-Host "Creating token $TokenName ..."
    $tokenBody = "{`"name`":`"$TokenName`",`"secondsToLive`":0}"
    $tokenJson = Invoke-GrafanaCurl "/api/serviceaccounts/$($sa.id)/tokens" -Method POST -BodyJson $tokenBody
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
} finally {
    if ($forward -and -not $forward.HasExited) { Stop-Process -Id $forward.Id -ErrorAction SilentlyContinue }
    Remove-Item -LiteralPath $forwardLog.FullName, $forwardErr.FullName -ErrorAction SilentlyContinue
}
