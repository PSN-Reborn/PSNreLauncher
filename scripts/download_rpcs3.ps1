param(
  [Parameter(Mandatory = $true)][string]$OutputDirectory,
  [string]$Tag = 'build-33afa21ffc9df88724b54fe610661dff569353ef',
  [string]$ExpectedSha256 = '5D92183594E983C454C296B87EE41FDADFC7C714A9A7D9F5B7DA87D9295A497C'
)
$ErrorActionPreference = 'Stop'
$api = Invoke-RestMethod -Uri "https://api.github.com/repos/RPCS3/rpcs3-binaries-win/releases/tags/$Tag" -Headers @{ 'User-Agent' = 'PSN-Reborn-CI' }
$asset = $api.assets | Where-Object { $_.name -match 'win64' -and $_.name -match '\.(7z|zip)$' } | Select-Object -First 1
if (-not $asset) { throw 'Official RPCS3 Windows x64 release asset not found.' }
$digest = $asset.digest
if ($ExpectedSha256 -notmatch '^[0-9a-fA-F]{64}$') { throw 'Pinned RPCS3 SHA-256 is invalid.' }
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$archive = Join-Path $OutputDirectory $asset.name
Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $archive
$hash = (Get-FileHash $archive -Algorithm SHA256).Hash
if ($hash -ne $ExpectedSha256.ToUpperInvariant()) { throw "RPCS3 archive SHA-256 mismatch: expected $ExpectedSha256, got $hash." }
Set-Content -Path (Join-Path $OutputDirectory 'rpcs3.json') -Value (@{ name = $asset.name; url = $asset.browser_download_url; sha256 = $hash; tag = $api.tag_name; digestSource = 'Pinned release tag and SHA-256' } | ConvertTo-Json)
& 7z x $archive "-o$OutputDirectory\payload" -y | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'RPCS3 archive extraction failed.' }
