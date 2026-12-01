$ErrorActionPreference = 'Stop'

$gatewayRoot = Split-Path -Parent $PSScriptRoot
$workspace = Split-Path -Parent $gatewayRoot
$gatewayEnv = Join-Path $gatewayRoot '.env'
$treatmentEnv = Join-Path $workspace 'syscad-traitement\.env'
$dossiersEnv = Join-Path $workspace 'syscad-dossiers\.env'

if (-not (Test-Path $gatewayEnv)) {
  Copy-Item (Join-Path $gatewayRoot '.env.example') $gatewayEnv
}
foreach ($path in @($treatmentEnv, $dossiersEnv)) {
  if (-not (Test-Path $path)) {
    throw "Copy the matching .env.example to .env and set the service DB passwords: $path"
  }
}

function Read-EnvFile([string] $path) {
  $values = @{}
  foreach ($line in Get-Content $path) {
    if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=(.*)$') {
      $values[$Matches[1]] = $Matches[2].Trim().Trim('"').Trim("'")
    }
  }
  return $values
}

function New-Secret {
  $bytes = New-Object byte[] 32
  $generator = [Security.Cryptography.RandomNumberGenerator]::Create()
  try { $generator.GetBytes($bytes) } finally { $generator.Dispose() }
  return [Convert]::ToBase64String($bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_')
}

function Set-EnvValue([string] $path, [string] $key, [string] $value) {
  $lines = @(Get-Content $path)
  $expression = '^\s*' + [regex]::Escape($key) + '\s*='
  $found = $false
  for ($index = 0; $index -lt $lines.Count; $index++) {
    if ($lines[$index] -match $expression) {
      $lines[$index] = "$key=$value"
      $found = $true
    }
  }
  if (-not $found) {
    $lines += "$key=$value"
  }
  $encoding = New-Object System.Text.UTF8Encoding -ArgumentList $false
  [System.IO.File]::WriteAllLines($path, [string[]]$lines, $encoding)
}

$gateway = Read-EnvFile $gatewayEnv
foreach ($key in @('KEYCLOAK_ADMIN_USERNAME', 'KEYCLOAK_ADMIN_PASSWORD', 'KEYCLOAK_DB_PASSWORD')) {
  if ([string]::IsNullOrWhiteSpace($gateway[$key])) {
    $value = if ($key -eq 'KEYCLOAK_ADMIN_USERNAME') { 'syscad-admin' } else { New-Secret }
    Set-EnvValue $gatewayEnv $key $value
  }
}

$gateway = Read-EnvFile $gatewayEnv
& (Join-Path $PSScriptRoot 'bootstrap-local-postgres.ps1')
if ($LASTEXITCODE -ne 0) {
  throw 'PostgreSQL bootstrap failed.'
}

Push-Location $gatewayRoot
try {
  docker compose --profile auth -f docker-compose.yml -f docker-compose.local.yml up -d keycloak
  if ($LASTEXITCODE -ne 0) {
    throw 'Could not start the Keycloak container.'
  }
} finally {
  Pop-Location
}

$port = if ([string]::IsNullOrWhiteSpace($gateway['KEYCLOAK_PORT'])) { '8082' } else { $gateway['KEYCLOAK_PORT'] }
$baseUrl = "http://localhost:$port"
$realmUrl = "$baseUrl/realms/syscad/.well-known/openid-configuration"
$ready = $false
for ($attempt = 0; $attempt -lt 60; $attempt++) {
  try {
    Invoke-RestMethod -Uri $realmUrl -TimeoutSec 3 | Out-Null
    $ready = $true
    break
  } catch {
    Start-Sleep -Seconds 3
  }
}
if (-not $ready) {
  throw "Keycloak did not become ready at $baseUrl within 3 minutes. Check: docker compose logs keycloak"
}

$adminBody = @{
  grant_type = 'password'
  client_id = 'admin-cli'
  username = $gateway['KEYCLOAK_ADMIN_USERNAME']
  password = $gateway['KEYCLOAK_ADMIN_PASSWORD']
}
$adminToken = Invoke-RestMethod -Method Post `
  -Uri "$baseUrl/realms/master/protocol/openid-connect/token" `
  -ContentType 'application/x-www-form-urlencoded' -Body $adminBody
$headers = @{ Authorization = "Bearer $($adminToken.access_token)" }
$client = Invoke-RestMethod -Uri "$baseUrl/admin/realms/syscad/clients?clientId=syscad-dossiers-service" -Headers $headers
if ($client.Count -ne 1) {
  throw 'The syscad-dossiers-service client was not found in the imported syscad realm.'
}
$clientId = $client[0].id
$clientSecret = Invoke-RestMethod `
  -Uri "$baseUrl/admin/realms/syscad/clients/$clientId/client-secret" -Headers $headers
$serviceAccount = Invoke-RestMethod `
  -Uri "$baseUrl/admin/realms/syscad/clients/$clientId/service-account-user" -Headers $headers
$businessRole = Invoke-RestMethod `
  -Uri "$baseUrl/admin/realms/syscad/roles/UTILISATEUR_AUTORISE" -Headers $headers
$mappingJson = ConvertTo-Json -InputObject @($businessRole) -Depth 10 -Compress
Invoke-RestMethod -Method Post `
  -Uri "$baseUrl/admin/realms/syscad/users/$($serviceAccount.id)/role-mappings/realm" `
  -Headers $headers -ContentType 'application/json' -Body $mappingJson | Out-Null

Set-EnvValue $gatewayEnv 'DOSSIERS_SERVICE_CLIENT_SECRET' $clientSecret.value
Set-EnvValue $dossiersEnv 'TRAITEMENT_OAUTH_CLIENT_SECRET' $clientSecret.value
Set-EnvValue $dossiersEnv 'TRAITEMENT_OAUTH_TOKEN_URI' "$baseUrl/realms/syscad/protocol/openid-connect/token"
Set-EnvValue $dossiersEnv 'OIDC_ISSUER_URI' "$baseUrl/realms/syscad"
Set-EnvValue $dossiersEnv 'OIDC_JWK_SET_URI' "$baseUrl/realms/syscad/protocol/openid-connect/certs"
Set-EnvValue $treatmentEnv 'OIDC_ISSUER_URI' "$baseUrl/realms/syscad"
Set-EnvValue $treatmentEnv 'OIDC_JWK_SET_URI' "$baseUrl/realms/syscad/protocol/openid-connect/certs"

Write-Output "Keycloak is ready at $baseUrl. Generated credentials are stored only in ignored local .env files."
