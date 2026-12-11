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
  if (!(Test-Path -LiteralPath "$install/distribution-files.json")) { throw 'Locked update lost ownership manifest.' }
  if ((Get-Content "$install/rpcs3.exe") -ne $before -or
      (Get-Content "$install/dev_hdd0/home/00000001/exdata/license.rap") -ne 'user license') {
    throw 'Failed update damaged original installation.'
  }
  # Intercept only the filesystem operation in this test scope, not production
  # validation. Corrupt the replacement after the real directory rename.
  $originalHashes = @{}
  foreach ($file in Get-ChildItem -LiteralPath $install -File -Recurse -Force) {
    $originalHashes[$file.FullName.Substring($install.Length + 1)] = (Get-FileHash -LiteralPath $file.FullName).Hash
  }
  function Rename-Item {
    param([string]$LiteralPath, [string]$NewName)
    Microsoft.PowerShell.Management\Rename-Item -LiteralPath $LiteralPath -NewName $NewName
    if ((Split-Path -Leaf $LiteralPath) -like '.rpcs3-stage-*') {
      $Destination = Join-Path (Split-Path -Parent $LiteralPath) $NewName
      Set-Content -LiteralPath (Join-Path $Destination 'rpcs3.exe') -Value 'corrupted after swap'
    }
  }
  $rolledBack = $false
  try {
    try { & "$PSScriptRoot/apply_rpcs3_update.ps1" -Archive $archive -ExpectedSha256 $digest -EmulatorDirectory $install }
    catch {
      if ($_.Exception.Message -notlike 'RPCS3 post-swap integrity check failed:*') { throw }
      $rolledBack = $true
    }
  } finally { Remove-Item Function:\Rename-Item }
  if (!$rolledBack) { throw 'Post-swap corruption was not rejected.' }
  $restored = @(Get-ChildItem -LiteralPath $install -File -Recurse -Force)
  if ($restored.Count -ne $originalHashes.Count) { throw 'Rollback changed file count.' }
  foreach ($file in $restored) {
    $relative = $file.FullName.Substring($install.Length + 1)
    if ((Get-FileHash -LiteralPath $file.FullName).Hash -ne $originalHashes[$relative]) {
      throw "Rollback did not restore original bytes: $relative"
    }
  }
  'Post-swap corruption rejected; original executable, ownership manifest and user data restored byte-for-byte.'
  'RPCS3 transactional update smoke passed.'
} finally {
  if (Test-Path $root) { Remove-Item $root -Recurse -Force }
}
