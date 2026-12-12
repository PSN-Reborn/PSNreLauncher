param(
  [Parameter(Mandatory = $true)][string]$OutputDirectory,
  [string]$Tag,
  [string]$ExpectedSha256,
  [ValidateSet('RPCS3/rpcs3-binaries-win', 'kkerneldev/rpcs3')]
  [string]$Repository = 'RPCS3/rpcs3-binaries-win'
)
$ErrorActionPreference = 'Stop'
$pinned = $PSBoundParameters.ContainsKey('Tag') -or $PSBoundParameters.ContainsKey('ExpectedSha256')
if ($pinned -and ($Tag -cnotmatch '^build-[a-f0-9]{40}$' -or $ExpectedSha256 -notmatch '^[0-9a-fA-F]{64}$')) {
    throw 'Pinned RPCS3 downloads require a build tag and SHA-256.'
}
$release = if ($pinned) { "tags/$Tag" } else { 'latest' }
$api = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repository/releases/$release" -Headers @{ 'User-Agent' = 'PSN-Reborn-CI' }
$pattern = '^rpcs3-v[0-9.]+-\d+-[a-f0-9]+_win64_msvc\.7z$'
$asset = $api.assets | Where-Object { $_.name -match $pattern } | Select-Object -First 1
if (-not $asset) { throw "Windows x64 release asset not found in $Repository." }
if ($api.tag_name -cnotmatch '^build-[a-f0-9]{40}$' -or
    ($pinned -and $api.tag_name -cne $Tag) -or
    $asset.browser_download_url -cne "https://github.com/$Repository/releases/download/$($api.tag_name)/$($asset.name)") {
    throw 'RPCS3 release tag or asset URL does not match the requested source.'
}
$digestSource = 'Pinned release tag and SHA-256'
if (-not $pinned) {
    if ($asset.digest -notmatch '^sha256:([0-9a-fA-F]{64})$') { throw 'RPCS3 release has no valid published SHA-256 digest.' }
    $ExpectedSha256 = $Matches[1]
    $digestSource = 'GitHub release asset digest'
}
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$archive = Join-Path $OutputDirectory $asset.name
Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $archive
$hash = (Get-FileHash $archive -Algorithm SHA256).Hash
if ($hash -ne $ExpectedSha256.ToUpperInvariant()) { throw "RPCS3 archive SHA-256 mismatch: expected $ExpectedSha256, got $hash." }
Set-Content -Path (Join-Path $OutputDirectory 'rpcs3.json') -Value (@{ name = $asset.name; url = $asset.browser_download_url; sha256 = $hash; tag = $api.tag_name; digestSource = $digestSource } | ConvertTo-Json)
& 7z x $archive "-o$OutputDirectory\payload" -y | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'RPCS3 archive extraction failed.' }
if (!(Test-Path (Join-Path $OutputDirectory 'payload/rpcs3.exe'))) { throw 'RPCS3 payload executable missing.' }
$license = Join-Path $OutputDirectory 'payload/LICENSE'
if ($Tag -ceq 'build-33afa21ffc9df88724b54fe610661dff569353ef' -and !(Test-Path -LiteralPath $license)) {
  Invoke-WebRequest -Uri "https://raw.githubusercontent.com/RPCS3/rpcs3/$($Tag.Substring(6))/LICENSE" -OutFile $license
  if ((Get-FileHash -LiteralPath $license -Algorithm SHA256).Hash -ne '39DB8F9ACF036595A2566EA3FE560BC7BD65D8749F088E0F4A4EF2F8A6CB4B34') {
    throw 'Pinned RPCS3 license SHA-256 mismatch.'
  }
}
