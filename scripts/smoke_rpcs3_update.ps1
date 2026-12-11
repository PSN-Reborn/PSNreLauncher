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
  if ($LASTEXITCODE -ne 0) { throw 'Test archive creation failed.' }
  $digest = (Get-FileHash $archive -Algorithm SHA256).Hash
  $result = & "$PSScriptRoot/apply_rpcs3_update.ps1" -Archive $archive -ExpectedSha256 $digest -EmulatorDirectory $install
  if ($LASTEXITCODE -ne 0 -or !(($result -join "`n") -match 'user data preserved')) { throw 'Updater smoke process failed.' }
  if ((Get-Content "$install/rpcs3.exe") -ne 'new binary') { throw 'New executable missing.' }
  if ((Get-Content "$install/dev_hdd0/home/00000001/exdata/license.rap") -ne 'user license') { throw 'User data lost.' }
  $before = Get-Content "$install/rpcs3.exe"
  $rejected = $false
  try { & "$PSScriptRoot/apply_rpcs3_update.ps1" -Archive $archive -ExpectedSha256 ('0' * 64) -EmulatorDirectory $install }
  catch {
    if ($_.Exception.Message -ne 'RPCS3 archive checksum mismatch.') { throw }
    $rejected = $true
  }
  if (!$rejected -or (Get-Content "$install/rpcs3.exe") -ne $before) { throw 'Checksum rejection failed.' }
  $manifest = Get-Content "$install/distribution-files.json" -Raw | ConvertFrom-Json
  if ($manifest.files.'rpcs3.exe' -ne (Get-FileHash "$install/rpcs3.exe").Hash) { throw 'Stale manifest after update.' }
  # A locked original executable must leave the entire installation intact.
  $lock = [IO.File]::Open("$install/rpcs3.exe", [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
  $failed = $false
  try {
    try { & "$PSScriptRoot/apply_rpcs3_update.ps1" -Archive $archive -ExpectedSha256 $digest -EmulatorDirectory $install }
    catch { $failed = $true }
  } finally { $lock.Dispose() }
  if (!$failed) { throw 'Locked installation was unexpectedly replaced.' }
  if ((Get-Content "$install/rpcs3.exe") -ne $before -or
      (Get-Content "$install/dev_hdd0/home/00000001/exdata/license.rap") -ne 'user license') {
    throw 'Failed update damaged original installation.'
  }
  'RPCS3 transactional update smoke passed.'
} finally {
  if (Test-Path $root) { Remove-Item $root -Recurse -Force }
}
