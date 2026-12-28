$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$frontend = Join-Path $root 'frontend'
if (Test-Path (Join-Path $frontend 'android')) { throw 'Android already exists. This script will not overwrite it.' }
$temp = Join-Path ([IO.Path]::GetTempPath()) ('mediai-' + [guid]::NewGuid().ToString('N'))
try {
 flutter create --org com.mediai --project-name mediai --platforms=android --no-pub $temp
 if ($LASTEXITCODE -ne 0) { throw 'flutter create failed' }
 Copy-Item (Join-Path $temp 'android') $frontend -Recurse
 Copy-Item (Join-Path $temp '.metadata') $frontend
 # debug-only loopback HTTP; release has no allowance
 $manifest = Join-Path $frontend 'android/app/src/debug/AndroidManifest.xml'
 @'
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-permission android:name="android.permission.INTERNET" />
    <application android:usesCleartextTraffic="true" />
</manifest>
'@ | Set-Content -Path $manifest -Encoding UTF8
 $main = Join-Path $frontend 'android/app/src/main/AndroidManifest.xml'
 (Get-Content $main -Raw).Replace('android:label="mediai"','android:label="MediAI"') | Set-Content $main -Encoding UTF8
 Push-Location $frontend
 try { flutter pub get; if ($LASTEXITCODE -ne 0) { throw 'flutter pub get failed' } } finally { Pop-Location }
} finally { if (Test-Path $temp) { Remove-Item $temp -Recurse -Force } }
