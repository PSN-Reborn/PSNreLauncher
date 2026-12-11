param([Parameter(Mandatory = $true)][string]$PackageDirectory, [switch]$RequireSetup)
$ErrorActionPreference = 'Stop'
$zip = Join-Path $PackageDirectory 'PSN-Reborn-Windows-x64.zip'
$sums = Join-Path $PackageDirectory 'SHA256SUMS.txt'
if (!(Test-Path $zip) -or !(Test-Path $sums)) { throw 'C# distribution output missing.' }
$verified = @{}
foreach ($line in Get-Content $sums) {
  if ($line -notmatch '^([A-Fa-f0-9]{64})  ([^/\\]+)$') { throw "Invalid checksum record: $line" }
  $name = $Matches[2]
  $expected = $Matches[1]
  if ($name -notin @('PSN-Reborn-Windows-x64.zip', 'PSN-Reborn-Setup-x64.exe') -or $verified.ContainsKey($name)) {
    throw "Unexpected checksum entry: $name"
  }
  $actual = (Get-FileHash -LiteralPath (Join-Path $PackageDirectory $name) -Algorithm SHA256).Hash
  if ($actual -ne $expected) { throw "Checksum mismatch: $name" }
  $verified[$name] = $actual
}
if (!$verified.ContainsKey('PSN-Reborn-Windows-x64.zip')) { throw 'Portable ZIP checksum missing.' }
if ($RequireSetup -and (-not $verified.ContainsKey('PSN-Reborn-Setup-x64.exe'))) {
  throw 'Setup.exe checksum missing.'
}
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [IO.Compression.ZipFile]::OpenRead((Resolve-Path $zip))
try {
  $entries = @($archive.Entries | ForEach-Object { $_.FullName.Replace('\', '/') })
   foreach ($required in @('PSNReborn.Desktop.exe', 'licenses/Avalonia.txt', 'licenses/SharpCompress.txt',
       'rpcs3/rpcs3.exe', 'rpcs3/LICENSE', 'rpcs3/distribution-files.json', 'rpcs3.json')) {
    if ($entries -notcontains "PSN-Reborn/$required") { throw "Portable archive missing: $required" }
  }
  if ($entries | Where-Object { $_ -match '(?i)(\.pup$|(^|/)dev_flash[23]?/|flutter_windows\.dll$)' }) {
    throw 'Firmware and Flutter are not allowed in the C# package.'
  }
} finally { $archive.Dispose() }

$extract = Join-Path $env:RUNNER_TEMP ('PSN Reborn ' + [char]0x65E5 + [char]0x672C + [char]0x8A9E + ' ' + [guid]::NewGuid().ToString('N'))
try {
  Expand-Archive -LiteralPath $zip -DestinationPath $extract
  $rpcs3 = Join-Path $extract 'PSN-Reborn/rpcs3'
  $ownership = Get-Content (Join-Path $rpcs3 'distribution-files.json') -Raw | ConvertFrom-Json -AsHashtable
  & "$PSScriptRoot/write_rpcs3_manifest.ps1" -PayloadDirectory $rpcs3
  $actual = Get-Content (Join-Path $rpcs3 'distribution-files.json') -Raw | ConvertFrom-Json -AsHashtable
  if ($ownership.schemaVersion -ne $actual.schemaVersion -or $ownership.files.Count -ne $actual.files.Count) {
    throw 'Extracted RPCS3 ownership inventory differs from package manifest.'
  }
  foreach ($name in $actual.files.Keys) {
    if ($ownership.files[$name] -ne $actual.files[$name]) { throw "Extracted RPCS3 hash mismatch: $name" }
  }
  Write-Output "Verified ZIP SHA-256 $($verified['PSN-Reborn-Windows-x64.zip']) and $($actual.files.Count) bundled RPCS3 files after Unicode path extraction."
} finally {
  if (Test-Path -LiteralPath $extract) { Remove-Item -LiteralPath $extract -Recurse -Force }
}
