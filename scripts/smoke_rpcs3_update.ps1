$ErrorActionPreference = 'Stop'
$root = Join-Path $env:RUNNER_TEMP ('rpcs3-update-' + [guid]::NewGuid().ToString('N'))
$payload = Join-Path $root 'payload'
$install = Join-Path $root 'rpcs3'
try {
  New-Item -ItemType Directory -Force -Path $payload, $install | Out-Null
  Set-Content "$payload/rpcs3.exe" 'new binary'
  Set-Content "$install/rpcs3.exe" 'old binary'
  $oldHash = (Get-FileHash "$install/rpcs3.exe" -Algorithm SHA256).Hash
  Set-Content "$install/distribution-files.json" (@{ schemaVersion = 1; files = @{ 'rpcs3.exe' = $oldHash } } | ConvertTo-Json)
  New-Item -ItemType Directory -Force "$install/dev_hdd0/home/00000001/exdata" | Out-Null
  Set-Content "$install/dev_hdd0/home/00000001/exdata/license.rap" 'user license'
  $archive = "$root/update.7z"
  & 7z a $archive "$payload/*" -mx=0 | Out-Null
  $digest = (Get-FileHash $archive -Algorithm SHA256).Hash
  $result = & "$PSScriptRoot/apply_rpcs3_update.ps1" -Archive $archive -ExpectedSha256 $digest -EmulatorDirectory $install
  if ($LASTEXITCODE -ne 0 -or $result -notmatch 'user data preserved') { throw 'Updater smoke process failed.' }
  if ((Get-Content "$install/rpcs3.exe") -ne 'new binary') { throw 'New executable missing.' }
  if ((Get-Content "$install/dev_hdd0/home/00000001/exdata/license.rap") -ne 'user license') { throw 'User data lost.' }
  $before = Get-Content "$install/rpcs3.exe"
  & "$PSScriptRoot/apply_rpcs3_update.ps1" -Archive $archive -ExpectedSha256 ('0' * 64) -EmulatorDirectory $install 2>$null
  if ($LASTEXITCODE -eq 0 -or (Get-Content "$install/rpcs3.exe") -ne $before) { throw 'Checksum failure changed installation.' }
  'RPCS3 transactional update smoke passed.'
} finally {
  if (Test-Path $root) { Remove-Item $root -Recurse -Force }
}
