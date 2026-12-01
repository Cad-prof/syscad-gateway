$ErrorActionPreference = 'Stop'

$workspace = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$gatewayEnv = Join-Path $workspace 'syscad-gateway\.env'
$treatmentEnv = Join-Path $workspace 'syscad-traitement\.env'
$dossiersEnv = Join-Path $workspace 'syscad-dossiers\.env'
$psql = 'C:\Program Files\PostgreSQL\18\bin\psql.exe'

if (-not (Test-Path $psql)) {
  throw "PostgreSQL 18 psql was not found at $psql."
}

function Read-EnvFile([string] $path) {
  if (-not (Test-Path $path)) {
    throw "Copy .env.example to .env before running this script: $path"
  }
  $values = @{}
  foreach ($line in Get-Content $path) {
    if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=(.*)$') {
      $values[$Matches[1]] = $Matches[2].Trim().Trim('"').Trim("'")
    }
  }
  return $values
}

$treatment = Read-EnvFile $treatmentEnv
$dossiers = Read-EnvFile $dossiersEnv
$gateway = Read-EnvFile $gatewayEnv
$required = @(
  @{ Values = $treatment; Keys = @('DB_MIGRATION_PASSWORD', 'DB_APP_PASSWORD') },
  @{ Values = $dossiers; Keys = @('DB_MIGRATION_PASSWORD', 'DB_APP_PASSWORD') },
  @{ Values = $gateway; Keys = @('KEYCLOAK_DB_PASSWORD') }
)
foreach ($group in $required) {
  foreach ($key in $group.Keys) {
    if ([string]::IsNullOrWhiteSpace($group.Values[$key])) {
      throw "Set $key in both service .env files before running this script."
    }
  }
}

$env:SYSCAD_OWNER_PASSWORD = $treatment['DB_MIGRATION_PASSWORD']
$env:SYSCAD_APP_PASSWORD = $treatment['DB_APP_PASSWORD']
$env:DOSSIERS_OWNER_PASSWORD = $dossiers['DB_MIGRATION_PASSWORD']
$env:DOSSIERS_APP_PASSWORD = $dossiers['DB_APP_PASSWORD']
$env:KEYCLOAK_DB_PASSWORD = $gateway['KEYCLOAK_DB_PASSWORD']

$configuredPostgresPasswords =
  @(
    @($treatment['POSTGRES_SUPERUSER_PASSWORD'], $dossiers['POSTGRES_SUPERUSER_PASSWORD']) |
      Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
      Select-Object -Unique
  )
if ($configuredPostgresPasswords.Count -gt 1) {
  throw 'The PostgreSQL superuser passwords in the two service .env files do not match.'
}
$securePassword = if ($configuredPostgresPasswords.Count -eq 1) {
  ConvertTo-SecureString -String $configuredPostgresPasswords[0] -AsPlainText -Force
} else {
  Read-Host 'PostgreSQL superuser password (postgres)' -AsSecureString
}
$passwordPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePassword)
$env:PGPASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($passwordPointer)

$sql = @'
\set ON_ERROR_STOP on
\set QUIET on
\getenv syscad_owner_pwd SYSCAD_OWNER_PASSWORD
\getenv syscad_app_pwd SYSCAD_APP_PASSWORD
\getenv dossiers_owner_pwd DOSSIERS_OWNER_PASSWORD
\getenv dossiers_app_pwd DOSSIERS_APP_PASSWORD
\getenv keycloak_db_pwd KEYCLOAK_DB_PASSWORD
\o NUL

SELECT format('CREATE ROLE syscad_owner LOGIN PASSWORD %L', :'syscad_owner_pwd')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'syscad_owner') \gexec
SELECT format('ALTER ROLE syscad_owner LOGIN PASSWORD %L', :'syscad_owner_pwd') \gexec
SELECT format('CREATE ROLE syscad_app LOGIN PASSWORD %L', :'syscad_app_pwd')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'syscad_app') \gexec
SELECT format('ALTER ROLE syscad_app LOGIN PASSWORD %L', :'syscad_app_pwd') \gexec
SELECT format('CREATE ROLE dossiers_owner LOGIN PASSWORD %L', :'dossiers_owner_pwd')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'dossiers_owner') \gexec
SELECT format('ALTER ROLE dossiers_owner LOGIN PASSWORD %L', :'dossiers_owner_pwd') \gexec
SELECT format('CREATE ROLE dossiers_app LOGIN PASSWORD %L', :'dossiers_app_pwd')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'dossiers_app') \gexec
SELECT format('ALTER ROLE dossiers_app LOGIN PASSWORD %L', :'dossiers_app_pwd') \gexec
SELECT format('CREATE ROLE keycloak_owner LOGIN PASSWORD %L', :'keycloak_db_pwd')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'keycloak_owner') \gexec
SELECT format('ALTER ROLE keycloak_owner LOGIN PASSWORD %L', :'keycloak_db_pwd') \gexec

SELECT 'CREATE DATABASE syscad OWNER syscad_owner'
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'syscad') \gexec
SELECT 'CREATE DATABASE syscad_dossiers OWNER dossiers_owner'
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'syscad_dossiers') \gexec
SELECT 'CREATE DATABASE syscad_keycloak OWNER keycloak_owner'
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'syscad_keycloak') \gexec
SELECT 'ALTER DATABASE syscad OWNER TO syscad_owner' \gexec
SELECT 'ALTER DATABASE syscad_dossiers OWNER TO dossiers_owner' \gexec
SELECT 'ALTER DATABASE syscad_keycloak OWNER TO keycloak_owner' \gexec

\connect syscad
SET client_min_messages TO warning;
CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE SCHEMA IF NOT EXISTS preparation AUTHORIZATION syscad_owner;
CREATE SCHEMA IF NOT EXISTS publie AUTHORIZATION syscad_owner;
CREATE SCHEMA IF NOT EXISTS journal AUTHORIZATION syscad_owner;
ALTER SCHEMA preparation OWNER TO syscad_owner;
ALTER SCHEMA publie OWNER TO syscad_owner;
ALTER SCHEMA journal OWNER TO syscad_owner;
GRANT CONNECT ON DATABASE syscad TO syscad_owner, syscad_app;
GRANT USAGE ON SCHEMA preparation, publie, journal TO syscad_app;
ALTER DEFAULT PRIVILEGES FOR ROLE syscad_owner IN SCHEMA preparation
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO syscad_app;
ALTER DEFAULT PRIVILEGES FOR ROLE syscad_owner IN SCHEMA publie
  GRANT SELECT, INSERT, UPDATE ON TABLES TO syscad_app;
ALTER DEFAULT PRIVILEGES FOR ROLE syscad_owner IN SCHEMA journal
  GRANT SELECT, INSERT ON TABLES TO syscad_app;
ALTER DEFAULT PRIVILEGES FOR ROLE syscad_owner
  GRANT USAGE, SELECT ON SEQUENCES TO syscad_app;
ALTER ROLE syscad_owner SET search_path = preparation, publie, journal, public;
ALTER ROLE syscad_app SET search_path = preparation, publie, journal, public;

\connect syscad_dossiers
SET client_min_messages TO warning;
CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE SCHEMA IF NOT EXISTS dossier AUTHORIZATION dossiers_owner;
CREATE SCHEMA IF NOT EXISTS journal AUTHORIZATION dossiers_owner;
ALTER SCHEMA dossier OWNER TO dossiers_owner;
ALTER SCHEMA journal OWNER TO dossiers_owner;
GRANT CONNECT ON DATABASE syscad_dossiers TO dossiers_owner, dossiers_app;
GRANT USAGE ON SCHEMA dossier, journal TO dossiers_app;
ALTER DEFAULT PRIVILEGES FOR ROLE dossiers_owner IN SCHEMA dossier
  GRANT SELECT, INSERT, UPDATE ON TABLES TO dossiers_app;
ALTER DEFAULT PRIVILEGES FOR ROLE dossiers_owner IN SCHEMA journal
  GRANT SELECT, INSERT ON TABLES TO dossiers_app;
ALTER DEFAULT PRIVILEGES FOR ROLE dossiers_owner
  GRANT USAGE, SELECT ON SEQUENCES TO dossiers_app;
ALTER ROLE dossiers_owner SET search_path = dossier, journal, public;
ALTER ROLE dossiers_app SET search_path = dossier, journal, public;
'@

try {
  $sql | & $psql -X -w -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5432 -U postgres -d postgres -f -
  if ($LASTEXITCODE -ne 0) {
    throw "PostgreSQL bootstrap failed with exit code $LASTEXITCODE."
  }
  Write-Output 'Local databases and service roles are ready; application passwords were not printed.'
}
finally {
  [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($passwordPointer)
  Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue
  Remove-Item Env:SYSCAD_OWNER_PASSWORD, Env:SYSCAD_APP_PASSWORD, Env:DOSSIERS_OWNER_PASSWORD, Env:DOSSIERS_APP_PASSWORD, Env:KEYCLOAK_DB_PASSWORD -ErrorAction SilentlyContinue
}
