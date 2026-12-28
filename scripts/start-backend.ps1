$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$env:MEDIAI_DB_USER = 'mediai_sprint'
$secret = Read-Host 'Enter your mediai_sprint MySQL password (not root password)' -AsSecureString
$ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secret)
try { $env:MEDIAI_DB_PASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) }
finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
$bytes = New-Object byte[] 32
$rng = [Security.Cryptography.RandomNumberGenerator]::Create()
try { $rng.GetBytes($bytes); $env:MEDIAI_JWT_SECRET = [Convert]::ToBase64String($bytes) }
finally { $rng.Dispose() }
Push-Location (Join-Path $root 'backend')
try { mvn spring-boot:run; if ($LASTEXITCODE -ne 0) { throw 'Maven failed. Read the error above.' } }
finally { Pop-Location; Remove-Item Env:MEDIAI_DB_PASSWORD,Env:MEDIAI_JWT_SECRET -ErrorAction SilentlyContinue }
