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
function Assert-NoLinks([string]$Directory) {
  $item = Get-Item -LiteralPath $Directory -Force
  if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Reparse point refused: $Directory" }
  foreach ($child in Get-ChildItem -LiteralPath $Directory -Force) {
    if ($child.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Reparse point refused: $($child.FullName)" }
    if ($child.PSIsContainer) { Assert-NoLinks $child.FullName }
  }
}
function Assert-RelativePath([string]$Relative) {
  if (!$Relative -or $Relative -match '(^[\\/]|:|(^|[\\/])\.\.?([\\/]|$)|[. ]$)') {
    throw "Unsafe update path: $Relative"
  }
}
Assert-NoLinks $root
$manifestPath = Join-Path $root 'distribution-files.json'
if (!(Test-Path -LiteralPath $manifestPath)) { throw 'RPCS3 ownership manifest is missing.' }
$manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
if ($manifest.schemaVersion -ne 1 -or !$manifest.files.'rpcs3.exe') { throw 'Invalid RPCS3 ownership manifest.' }
$owned = @{}
foreach ($property in @($manifest.files.PSObject.Properties)) {
  $relative = $property.Name.Replace('/', '\')
  Assert-RelativePath $relative
  if ([string]$property.Value -notmatch '^[0-9a-fA-F]{64}$') { throw 'Invalid ownership hash.' }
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
$oldMoved = $false
try {
  # Validate archive entries before extraction. Refuse links and traversal.
  $listing = & 7z l -slt -- $Archive
  if ($LASTEXITCODE -ne 0) { throw 'RPCS3 archive listing failed.' }
  $entries = $false
  foreach ($line in $listing) {
    if ($line -eq '----------') { $entries = $true; continue }
    if (!$entries) { continue }
    if ($line -match '^Path = (.*)$') { Assert-RelativePath $Matches[1] }
    if ($line -match '^(Symbolic Link|Hard Link) = .+' -or $line -match '^Attributes = .*l[rwxs-]{9}') {
      throw 'Archive links are not permitted.'
    }
  }
  if (!$entries) { throw 'Archive entry listing missing.' }
  New-Item -ItemType Directory -Force -Path $stage | Out-Null
  & 7z x $Archive "-o$stage" -y | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'RPCS3 archive extraction failed.' }
  Assert-NoLinks $stage
  $stageRoot = (Get-Item -LiteralPath $stage).FullName.TrimEnd('\', '/')
  foreach ($item in Get-ChildItem -LiteralPath $stage -Recurse -Force) {
    if (($item.FullName -ne $stageRoot) -and !$item.FullName.StartsWith("$stageRoot\", [StringComparison]::OrdinalIgnoreCase)) {
      throw 'RPCS3 archive contains an unsafe path.'
    }
  }
  if (!(Test-Path -LiteralPath (Join-Path $stage 'rpcs3.exe'))) { throw 'Staged rpcs3.exe is missing.' }
  & "$PSScriptRoot/write_rpcs3_manifest.ps1" -PayloadDirectory $stage
  foreach ($item in Get-ChildItem -LiteralPath $root -Recurse -Force) {
    $relative = $item.FullName.Substring($root.Length + 1)
    if ($relative -eq 'distribution-files.json') { continue }
    if ($owned.ContainsKey($relative)) { continue }
    $destination = Join-Path $stage $relative
    if ($item.PSIsContainer) {
      if ((Test-Path -LiteralPath $destination) -and !(Test-Path -LiteralPath $destination -PathType Container)) {
        throw "Update conflicts with user directory: $relative"
      }
      New-Item -ItemType Directory -Force -Path $destination | Out-Null
      continue
    }
    if (Test-Path -LiteralPath $destination) { throw "Update conflicts with personal file: $relative" }
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $destination) | Out-Null
    Copy-Item -LiteralPath $item.FullName -Destination $destination
    if ((Get-FileHash -LiteralPath $item.FullName).Hash -ne (Get-FileHash -LiteralPath $destination).Hash) {
      throw "User data copy verification failed: $relative"
    }
  }
  $stagedHashes = @{}
  foreach ($file in Get-ChildItem -LiteralPath $stage -Recurse -File -Force) {
    $stagedHashes[$file.FullName.Substring($stage.Length + 1)] = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
  }
  Rename-Item -LiteralPath $root -NewName (Split-Path -Leaf $backup)
  $oldMoved = $true
  Rename-Item -LiteralPath $stage -NewName (Split-Path -Leaf $root)
  $swapped = $true
  if (!(Test-Path -LiteralPath (Join-Path $root 'rpcs3.exe'))) { throw 'RPCS3 update validation failed.' }
  foreach ($relative in $stagedHashes.Keys) {
    $installed = Join-Path $root $relative
    if (!(Test-Path -LiteralPath $installed -PathType Leaf) -or
        (Get-FileHash -LiteralPath $installed -Algorithm SHA256).Hash -ne $stagedHashes[$relative]) {
      throw "RPCS3 post-swap integrity check failed: $relative"
    }
  }
  # Retain the complete original directory, including firmware and settings.
  # Backup cleanup is separate from committing or rolling back an update.
  "Original RPCS3 retained at: $backup"
  'RPCS3 update applied; user data preserved.'
} catch {
  if ($swapped) { Remove-Tree $root }
  if ($oldMoved -and (Test-Path -LiteralPath $backup)) { Rename-Item -LiteralPath $backup -NewName (Split-Path -Leaf $root) }
  throw
} finally {
  Remove-Tree $stage
}
