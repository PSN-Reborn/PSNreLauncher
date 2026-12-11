param(
  [Parameter(Mandatory = $true)][string]$Archive,
  [Parameter(Mandatory = $true)][string]$Emulator
)
$ErrorActionPreference = 'Stop'
$parent = Split-Path -Parent $Emulator
$stage = Join-Path $parent ('.rpcs3-stage-' + [guid]::NewGuid().ToString('N'))
$backup = Join-Path $parent ('.rpcs3-backup-' + [guid]::NewGuid().ToString('N'))
try {
  New-Item -ItemType Directory -Path $stage | Out-Null
  & 7z x $Archive "-o$stage" -y | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'RPCS3 archive extraction failed.' }
  $exe = Get-ChildItem $stage -Filter rpcs3.exe -Recurse | Select-Object -First 1
  if (!$exe) { throw 'RPCS3 archive contains no rpcs3.exe.' }
  if ($exe.Directory.FullName -ne $stage) {
    Get-ChildItem $exe.Directory.FullName -Force | Move-Item -Destination $stage -Force
  }
  if (Test-Path $Emulator) { Move-Item $Emulator $backup }
  Move-Item $stage $Emulator
  if (Test-Path (Join-Path $backup 'dev_hdd0')) {
    Copy-Item (Join-Path $backup 'dev_hdd0') (Join-Path $Emulator 'dev_hdd0') -Recurse -Force
  }
  if (!(Test-Path (Join-Path $Emulator 'rpcs3.exe'))) { throw 'Staged RPCS3 executable is missing.' }
  Remove-Item $backup -Recurse -Force
  'RPCS3 update applied; user data preserved.'
} catch {
  if (Test-Path $Emulator) { Remove-Item $Emulator -Recurse -Force }
  if (Test-Path $backup) { Move-Item $backup $Emulator }
  throw
} finally {
  if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
}
