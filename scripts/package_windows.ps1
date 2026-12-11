param([Parameter(Mandatory = $true)][string]$LauncherBuild, [Parameter(Mandatory = $true)][string]$Rpcs3Payload, [Parameter(Mandatory = $true)][string]$OutputDirectory)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$stage = Join-Path $OutputDirectory 'PSN-Reborn'
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
Copy-Item $LauncherBuild $stage -Recurse
New-Item -ItemType Directory -Force -Path (Join-Path $stage 'rpcs3') | Out-Null
Copy-Item (Join-Path $Rpcs3Payload '*') (Join-Path $stage 'rpcs3') -Recurse -Force
& "$PSScriptRoot/write_rpcs3_manifest.ps1" -PayloadDirectory (Join-Path $stage 'rpcs3')
$releaseManifest = Join-Path (Split-Path -Parent $Rpcs3Payload) 'rpcs3.json'
if (!(Test-Path -LiteralPath $releaseManifest)) { throw 'RPCS3 release metadata missing.' }
Copy-Item -LiteralPath $releaseManifest -Destination (Join-Path $stage 'rpcs3.json')
Set-Content (Join-Path $stage 'BUILD-MANIFEST.txt') "PSN Reborn`nRPCS3 payload: $Rpcs3Payload`nSource: $env:GITHUB_SHA"
Compress-Archive -Path $stage -DestinationPath (Join-Path $OutputDirectory 'PSN-Reborn-Windows-x64.zip') -CompressionLevel Fastest
$checksumLines = Get-ChildItem $OutputDirectory -File | Get-FileHash -Algorithm SHA256 | ForEach-Object { "$($_.Hash)  $(Split-Path -Leaf $_.Path)" }
Set-Content -Path (Join-Path $OutputDirectory 'SHA256SUMS.txt') -Value $checksumLines
