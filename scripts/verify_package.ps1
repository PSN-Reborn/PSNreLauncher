param([Parameter(Mandatory = $true)][string]$PackageDirectory)
$ErrorActionPreference = 'Stop'
$zip = Join-Path $PackageDirectory 'PSN-Reborn-Windows-x64.zip'
$sums = Join-Path $PackageDirectory 'SHA256SUMS.txt'
if (!(Test-Path $zip) -or !(Test-Path $sums)) { throw 'Distribution output missing.' }
if ((Get-Item $zip).Length -lt 1024) { throw 'Distribution archive unexpectedly small.' }
if (!(Select-String -Path $sums -Pattern 'PSN-Reborn-Windows-x64.zip')) { throw 'Checksum missing.' }
