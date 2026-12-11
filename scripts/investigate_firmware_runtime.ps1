param([Parameter(Mandatory = $true)][string]$Root)
$ErrorActionPreference = 'Stop'
$Root = [IO.Path]::GetFullPath($Root)
$report = Join-Path $Root 'report'
New-Item -ItemType Directory -Force $report | Out-Null
$archive = Join-Path $Root 'rpcs3.7z'
$pup = Join-Path $Root 'PS3UPDAT.PUP'
$api = Invoke-RestMethod 'https://api.github.com/repos/RPCS3/rpcs3-binaries-win/releases/latest' -Headers @{ 'User-Agent' = 'PSN-Reborn-root-cause' }
$asset = $api.assets | Where-Object { $_.name -match 'win64.*\.7z$' } | Select-Object -First 1
if (!$asset -or $asset.digest -notmatch '^sha256:[0-9a-fA-F]{64}$') { throw 'Official RPCS3 release digest missing.' }
Invoke-WebRequest $asset.browser_download_url -OutFile $archive
if ((Get-FileHash $archive -Algorithm SHA256).Hash -ne $asset.digest.Substring(7).ToUpperInvariant()) { throw 'RPCS3 archive digest mismatch.' }
$page = (Invoke-WebRequest 'https://www.playstation.com/en-us/support/hardware/ps3/system-software/').Content
$url = [regex]::Matches($page, 'href\s*=\s*["''](https?://[^"''<>\s]+/PS3UPDAT\.PUP)["'']', 'IgnoreCase') |
  ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -match '^https?://dus\d{2}\.ps3\.update\.playstation\.net/update/ps3/image/.*/PS3UPDAT\.PUP$' } | Select-Object -Unique
if (@($url).Count -ne 1) { throw 'Sony PUP URL missing or ambiguous.' }
Invoke-WebRequest $url -OutFile $pup
Set-Content "$report/release.txt" "RPCS3 tag: $($api.tag_name)`nArchive: $($asset.name)`nArchive SHA256: $((Get-FileHash $archive -Algorithm SHA256).Hash)`nPUP URL: $url`nPUP SHA256: $((Get-FileHash $pup -Algorithm SHA256).Hash)"

$extract = Join-Path $Root 'official'
New-Item -ItemType Directory -Force $extract | Out-Null
& 7z x $archive "-o$extract" -y | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'RPCS3 extraction failed.' }
$payload = Get-ChildItem $extract -Filter rpcs3.exe -Recurse -File | Select-Object -First 1
if (!$payload) { throw 'RPCS3 executable missing.' }
$official = $payload.Directory.FullName
$packaged = Join-Path $Root 'packaged/rpcs3'
New-Item -ItemType Directory -Force $packaged | Out-Null
Copy-Item "$official/*" $packaged -Recurse -Force

function Run-Scenario([string]$Name, [string]$Directory) {
  $scenario = Join-Path $report $Name
  New-Item -ItemType Directory -Force "$scenario/log" | Out-Null
  New-Item -ItemType Directory -Force "$scenario/home" | Out-Null
  $exe = Join-Path $Directory 'rpcs3.exe'
  $envBefore = Get-ChildItem Env: | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Value)" }
  $envBefore | Set-Content "$scenario/environment.txt"
  Set-Content "$scenario/working-directory.txt" (Get-Location).Path
  $process = Start-Process $exe -ArgumentList "--headless --installfw `"$pup`"" -WorkingDirectory $Directory -PassThru -Wait -RedirectStandardOutput "$scenario/stdout.log" -RedirectStandardError "$scenario/stderr.log"
  "ExitCode: $($process.ExitCode)" | Set-Content "$scenario/result.txt"
  Get-FileHash $exe -Algorithm SHA256 | Format-List | Add-Content "$scenario/result.txt"
  foreach ($file in @('dev_flash/vsh/etc/version.txt', 'dev_flash/sys/external/liblv2.sprx')) {
    $path = Join-Path $Directory $file
    if (Test-Path $path) { Get-FileHash $path -Algorithm SHA256 | Format-List | Add-Content "$scenario/result.txt" }
  }
  if (Test-Path "$Directory/log/RPCS3.log") { Copy-Item "$Directory/log/RPCS3.log" "$scenario/RPCS3.log" }
  $scenario
}

$directDir = Join-Path $Root 'direct'
New-Item -ItemType Directory -Force $directDir | Out-Null
Copy-Item "$official/*" $directDir -Recurse -Force
$directResult = Run-Scenario 'direct-official' $directDir
$packagedResult = Run-Scenario 'packaged-copy' $packaged
Get-FileHash "$directDir/rpcs3.exe", "$packaged/rpcs3.exe" -Algorithm SHA256 | Format-List | Set-Content "$report/executable-hashes.txt"
Get-WinEvent -FilterHashtable @{ LogName='Application'; StartTime=(Get-Date).AddMinutes(-20) } -ErrorAction SilentlyContinue |
  Where-Object { $_.Message -match 'rpcs3|0xc0000409|stack|dll' } |
  Format-List TimeCreated,ProviderName,Id,Message | Set-Content "$report/windows-events.txt"
"Direct: $directResult`nPackaged: $packagedResult`nLauncher scenario: run Rpcs3Service with PSN_FIRMWARE_TEST_ROOT=$Root/launcher and PSN_FIRMWARE_TEST_PUP=$pup" |
  Tee-Object -FilePath $env:GITHUB_STEP_SUMMARY -Append
