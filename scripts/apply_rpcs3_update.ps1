param(
  [Parameter(Mandatory = $true)][string]$Archive,
  [Parameter(Mandatory = $true)][string]$ExpectedSha256,
  [Parameter(Mandatory = $true)][string]$EmulatorDirectory
)
$ErrorActionPreference = 'Stop'
function Remove-Tree([string]$Path) {
  if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Recurse -Force }
}
if (!(Test-Path -LiteralPath $Archive)) { throw 'RPCS3 update archive is missing.' }
if ($ExpectedSha256 -notmatch '^[0-9a-fA-F]{64}$') { throw 'RPCS3 archive digest is invalid.' }
$archiveHash = (Get-FileHash -LiteralPath $Archive -Algorithm SHA256).Hash
if ($archiveHash -cne $ExpectedSha256.ToUpperInvariant()) { throw 'RPCS3 archive checksum mismatch.' }
$root = [IO.Path]::GetFullPath($EmulatorDirectory).TrimEnd('\', '/')
$manifestPath = Join-Path $root 'distribution-files.json'
if (!(Test-Path -LiteralPath $manifestPath)) { throw 'RPCS3 ownership manifest is missing.' }
$manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
$owned = @{}
foreach ($property in @($manifest.files.PSObject.Properties)) {
  $relative = $property.Name.Replace('/', '\')
  $path = Join-Path $root $relative
  if (!(Test-Path -LiteralPath $path)) { throw "Owned RPCS3 file is missing: $relative" }
  if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -cne ([string]$property.Value).ToUpperInvariant()) {
    throw "Owned RPCS3 file was modified: $relative"
  }
  $owned[$relative] = $true
}
$parent = Split-Path -Parent $root
$stage = Join-Path $parent ('.rpcs3-stage-' + [guid]::NewGuid().ToString('N'))
$backup = Join-Path $parent ('.rpcs3-backup-' + [guid]::NewGuid().ToString('N'))
$swapped = $false
try {
  New-Item -ItemType Directory -Force -Path $stage | Out-Null
  & 7z x $Archive "-o$stage" -y | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'RPCS3 archive extraction failed.' }
  $stageRoot = (Get-Item -LiteralPath $stage).FullName.TrimEnd('\', '/')
  foreach ($item in Get-ChildItem -LiteralPath $stage -Recurse -Force) {
    if (($item.FullName -ne $stageRoot) -and !$item.FullName.StartsWith("$stageRoot\", [StringComparison]::OrdinalIgnoreCase)) {
      throw 'RPCS3 archive contains an unsafe path.'
    }
  }
  $binary = Get-ChildItem -LiteralPath $stage -Filter 'rpcs3.exe' -Recurse -File | Select-Object -First 1
  if (!$binary) { throw 'RPCS3 archive contains no rpcs3.exe.' }
  if ($binary.Directory.FullName -ne $stageRoot) {
    Get-ChildItem -LiteralPath $binary.Directory.FullName -Force | Move-Item -Destination $stage -Force
  }
  if (!(Test-Path -LiteralPath (Join-Path $stage 'rpcs3.exe'))) { throw 'Staged rpcs3.exe is missing.' }
  Move-Item -LiteralPath $root -Destination $backup
  Move-Item -LiteralPath $stage -Destination $root
  $swapped = $true
  foreach ($item in Get-ChildItem -LiteralPath $backup -Recurse -File -Force) {
    $relative = $item.FullName.Substring($backup.Length + 1)
    if ($owned.ContainsKey($relative)) { continue }
    $destination = Join-Path $root $relative
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $destination) | Out-Null
    if (!(Test-Path -LiteralPath $destination)) { Copy-Item -LiteralPath $item.FullName -Destination $destination }
  }
  if (!(Test-Path -LiteralPath (Join-Path $root 'rpcs3.exe'))) { throw 'RPCS3 update validation failed.' }
  Remove-Tree $backup
  'RPCS3 update applied; user data preserved.'
} catch {
  if ($swapped) { Remove-Tree $root }
  if (Test-Path -LiteralPath $backup) { Move-Item -LiteralPath $backup -Destination $root }
  throw
} finally {
  Remove-Tree $stage
}
