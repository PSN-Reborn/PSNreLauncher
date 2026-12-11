param([Parameter(Mandatory = $true)][string]$PackageDirectory)
$ErrorActionPreference = 'Stop'
$zip = Join-Path $PackageDirectory 'PSN-Reborn-Windows-x64.zip'
$sums = Join-Path $PackageDirectory 'SHA256SUMS.txt'
if (!(Test-Path $zip) -or !(Test-Path $sums)) { throw 'C# distribution output missing.' }
foreach ($line in Get-Content $sums) {
  if ($line -notmatch '^([A-Fa-f0-9]{64})  ([^/\\]+)$') { throw "Invalid checksum record: $line" }
  $actual = (Get-FileHash (Join-Path $PackageDirectory $Matches[2]) -Algorithm SHA256).Hash
  if ($actual -ne $Matches[1]) { throw "Checksum mismatch: $($Matches[2])" }
}
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [IO.Compression.ZipFile]::OpenRead((Resolve-Path $zip))
try {
  $entries = @($archive.Entries | ForEach-Object { $_.FullName.Replace('\', '/') })
  foreach ($required in @('PSNReborn.Desktop.exe', 'rpcs3/rpcs3.exe', 'rpcs3/distribution-files.json', 'rpcs3.json')) {
    if ($entries -notcontains "PSN-Reborn/$required") { throw "Portable archive missing: $required" }
  }
  if ($entries | Where-Object { $_ -match '(?i)(^|/)PS3UPDAT\.PUP$' }) { throw 'Firmware must not be distributed.' }
} finally { $archive.Dispose() }
