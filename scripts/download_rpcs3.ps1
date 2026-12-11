param([Parameter(Mandatory = $true)][string]$OutputDirectory)
$ErrorActionPreference = 'Stop'
$api = Invoke-RestMethod -Uri 'https://api.github.com/repos/RPCS3/rpcs3-binaries-win/releases/latest' -Headers @{ 'User-Agent' = 'PSN-Reborn-CI' }
$asset = $api.assets | Where-Object { $_.name -match 'win64' -and $_.name -match '\.(7z|zip)$' } | Select-Object -First 1
if (-not $asset) { throw 'Official RPCS3 Windows x64 release asset not found.' }
$digest = $asset.digest
if ($digest -notmatch '^sha256:[0-9a-fA-F]{64}$') { throw 'RPCS3 release has no valid published SHA-256 digest.' }
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$archive = Join-Path $OutputDirectory $asset.name
Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $archive
$hash = (Get-FileHash $archive -Algorithm SHA256).Hash
if ($hash -ne $digest.Substring(7).ToUpperInvariant()) { throw 'RPCS3 archive SHA-256 mismatch.' }
Set-Content -Path (Join-Path $OutputDirectory 'rpcs3.json') -Value (@{ name = $asset.name; url = $asset.browser_download_url; sha256 = $hash; tag = $api.tag_name; digestSource = 'GitHub release asset digest' } | ConvertTo-Json)
& 7z x $archive "-o$OutputDirectory\payload" -y | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'RPCS3 archive extraction failed.' }
