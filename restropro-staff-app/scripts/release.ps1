<#
  Builds the POS AllKh staff app (Android APK) and publishes it as an in-app update.

    powershell -ExecutionPolicy Bypass -File scripts\release.ps1
    powershell -ExecutionPolicy Bypass -File scripts\release.ps1 -Notes "New payment screen"
    powershell -ExecutionPolicy Bypass -File scripts\release.ps1 -SkipUpload
    powershell -ExecutionPolicy Bypass -File scripts\release.ps1 -Server root@other-host -RemoteDir /opt/restro-pos/staff-app-releases

  The build number is the minutes since 2026-01-01 (UTC), so every release is
  higher than the last whatever branch is checked out. Installed apps read <POS address>/staff-app/latest.json, see the higher
  build and offer "Update". latest.json is uploaded last, so no app ever sees a
  version whose APK is still uploading.

  Always build releases on the same computer (same Android signing key), or
  Android refuses the update and the app would have to be reinstalled.
#>
param(
  [string]$Notes = '',
  [string]$Server = 'root@10.36.200.125',
  [string]$RemoteDir = '/opt/restro-pos/staff-app-releases',
  [string]$Brand = 'brands/production.json',
  [switch]$SkipUpload
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path $PSScriptRoot -Parent

function Invoke-Step([string]$Title, [scriptblock]$Block) {
  Write-Host "==> $Title" -ForegroundColor Cyan
  & $Block
  if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) { throw "$Title failed (exit code $LASTEXITCODE)." }
}

Push-Location $Root
try {
  $build = [int][math]::Floor(((Get-Date).ToUniversalTime() - [datetime]'2026-01-01').TotalMinutes)
  $version = ((Select-String -Path pubspec.yaml -Pattern '^version:\s*([0-9.]+)').Matches[0].Groups[1].Value)
  Invoke-Step 'Getting packages' { flutter pub get }
  Invoke-Step "Building POS AllKh Staff $version ($build)" {
    flutter build apk --release --dart-define-from-file=$Brand --build-number=$build --build-name=$version
  }
  $apk = 'build\app\outputs\flutter-apk\app-release.apk'
  if (-not (Test-Path $apk)) { throw "Expected build output $apk is missing." }
  $name = "POSAllKh-Staff-$build.apk"
  New-Item -ItemType Directory -Force dist | Out-Null
  Copy-Item $apk "dist\$name" -Force
  $latest = [ordered]@{ build = $build; version = $version; file = $name; notes = $Notes; date = (Get-Date).ToString('s') }
  $latest | ConvertTo-Json | Set-Content -Encoding UTF8 dist\latest.json

  if ($SkipUpload) {
    Write-Host "Built (not uploaded): dist\$name" -ForegroundColor Green
    return
  }

  Invoke-Step "Preparing $Server`:$RemoteDir" { ssh $Server "mkdir -p '$RemoteDir'" }
  Invoke-Step 'Uploading APK' { scp "dist\$name" "${Server}:$RemoteDir/" }
  # Stable download link for new phones: <POS address>/staff-app/POSAllKh-Staff.apk
  Invoke-Step 'Updating download link' {
    ssh $Server "cp -f '$RemoteDir/$name' '$RemoteDir/POSAllKh-Staff.apk' && chmod -R a+rX '$RemoteDir'"
  }
  # Last: this is what tells installed apps a new version exists.
  Invoke-Step 'Publishing update (latest.json)' {
    scp dist\latest.json "${Server}:$RemoteDir/latest.json.tmp"
    if ($LASTEXITCODE -eq 0) { ssh $Server "mv -f '$RemoteDir/latest.json.tmp' '$RemoteDir/latest.json' && chmod a+r '$RemoteDir/latest.json'" }
  }
  Write-Host "Released POS AllKh Staff $version ($build). Phones and tablets offer the update when the app opens." -ForegroundColor Green
}
finally {
  Pop-Location
}
