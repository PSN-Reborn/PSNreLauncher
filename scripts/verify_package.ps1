param([Parameter(Mandatory = $true)][string]$PackageDirectory)
$ErrorActionPreference = 'Stop'
$zip = Join-Path $PackageDirectory 'PSN-Reborn-Windows-x64.zip'
$sums = Join-Path $PackageDirectory 'SHA256SUMS.txt'
if (!(Test-Path $zip) -or !(Test-Path $sums)) { throw 'Distribution output missing.' }
if ((Get-Item $zip).Length -lt 1024) { throw 'Distribution archive unexpectedly small.' }
foreach ($line in Get-Content $sums) {
    if ($line -notmatch '^([A-Fa-f0-9]{64})  ([^/\\]+)$') { throw "Invalid checksum record: $line" }
    $expected = $Matches[1]
    $file = Join-Path $PackageDirectory $Matches[2]
    if (!(Test-Path $file) -or (Get-FileHash $file -Algorithm SHA256).Hash -ne $expected) {
        throw "Checksum mismatch: $file"
    }
}
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [IO.Compression.ZipFile]::OpenRead((Resolve-Path $zip))
try {
    $entries = @($archive.Entries | ForEach-Object { $_.FullName.Replace('\', '/') })
    foreach ($required in @('psn_reborn.exe', 'flutter_windows.dll', 'data/icudtl.dat', 'data/flutter_assets/AssetManifest.bin', 'rpcs3/rpcs3.exe')) {
        if ($entries -notcontains "PSN-Reborn/$required") { throw "Portable archive missing: $required" }
    }
    if ($entries | Where-Object { $_ -match '(?i)(^|/)PS3UPDAT\.PUP$' }) { throw 'Firmware must not be distributed.' }
} finally {
    $archive.Dispose()
}
