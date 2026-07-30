# Generate secrets/age.key (gitignored) and ensure .sops.yaml contains the public key.
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$AgeKey = Join-Path $Root "secrets\age.key"
$SopsYaml = Join-Path $Root ".sops.yaml"

New-Item -ItemType Directory -Force -Path (Join-Path $Root "secrets") | Out-Null

if (-not (Test-Path $AgeKey)) {
    Write-Host "Generating $AgeKey ..."
    age-keygen -o $AgeKey
} else {
    Write-Host "Using existing $AgeKey"
}

$Pub = (age-keygen -y $AgeKey).Trim()
Write-Host "Age public key: $Pub"

$content = @"
# Public Age key only — private key in secrets/age.key (gitignored). Regenerate: make sops-setup
creation_rules:
  - path_regex: .*\.secret\.(plain|enc)\.yaml`$
    encrypted_regex: ^(data|stringData)`$
    age: $Pub
"@
Set-Content -Path $SopsYaml -Value $content -NoNewline -Encoding utf8
Write-Host "Wrote $SopsYaml"
Write-Host "Next: make sops-encrypt-overlays  (after editing *.secret.plain.yaml)"
