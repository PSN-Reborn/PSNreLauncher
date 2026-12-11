param(
  [Parameter(Mandatory = $true)][string]$Root,
  [Parameter(Mandatory = $true)][string]$LauncherBuild
)
$ErrorActionPreference = 'Stop'
$Root = [IO.Path]::GetFullPath($Root)
$report = Join-Path $Root 'report'
New-Item -ItemType Directory -Force $report | Out-Null
$archive = Join-Path $Root 'rpcs3.7z'
$pup = Join-Path $Root 'PS3UPDAT.PUP'
$api = Invoke-RestMethod 'https://api.github.com/repos/RPCS3/rpcs3-binaries-win/releases/tags/build-33afa21ffc9df88724b54fe610661dff569353ef' -Headers @{ 'User-Agent' = 'PSN-Reborn-root-cause' }
$asset = $api.assets | Where-Object { $_.name -match 'win64.*\.7z$' } | Select-Object -First 1
if (!$asset -or $asset.digest -notmatch '^sha256:[0-9a-fA-F]{64}$') { throw 'Official RPCS3 release digest missing.' }
Invoke-WebRequest $asset.browser_download_url -OutFile $archive
if ((Get-FileHash $archive -Algorithm SHA256).Hash -ne $asset.digest.Substring(7).ToUpperInvariant()) { throw 'RPCS3 archive digest mismatch.' }
$page = (Invoke-WebRequest 'https://www.playstation.com/en-us/support/hardware/ps3/system-software/').Content
$url = [regex]::Matches($page, 'href\s*=\s*["''](https?://[^"''<>\s]+/PS3UPDAT\.PUP)["'']', 'IgnoreCase') |
  ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -match '^https?://dus\d{2}\.ps3\.update\.playstation\.net/update/ps3/image/.*/PS3UPDAT\.PUP$' } | Select-Object -Unique
if (@($url).Count -ne 1) { throw 'Sony PUP URL missing or ambiguous.' }
Invoke-WebRequest $url -MaximumRedirection 0 -OutFile $pup
$handle = [IO.File]::OpenRead($pup)
try {
  $header = [byte[]]::new(8)
  if ($handle.Length -lt 48 -or $handle.Read($header,0,8) -ne 8 -or [Convert]::ToHexString($header) -ne '5343455546000000') { throw 'Invalid PUP header.' }
} finally { $handle.Dispose() }
Set-Content "$report/release.txt" "RPCS3 tag: $($api.tag_name)`nArchive: $($asset.name)`nArchive SHA256: $((Get-FileHash $archive -Algorithm SHA256).Hash)`nPUP URL: $url`nPUP SHA256: $((Get-FileHash $pup -Algorithm SHA256).Hash)"

$extract = Join-Path $Root 'official'
New-Item -ItemType Directory -Force $extract | Out-Null
& 7z x $archive "-o$extract" -y | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'RPCS3 extraction failed.' }
$payload = Get-ChildItem $extract -Filter rpcs3.exe -Recurse -File | Select-Object -First 1
if (!$payload) { throw 'RPCS3 executable missing.' }
$official = $payload.Directory.FullName
$manifest = @{ tag=$api.tag_name; name=$asset.name; sha256=(Get-FileHash $archive).Hash; url=$asset.browser_download_url }
$manifest | ConvertTo-Json | Set-Content (Join-Path (Split-Path -Parent $official) 'rpcs3.json')
& "$PSScriptRoot/package_windows.ps1" -LauncherBuild $LauncherBuild -Rpcs3Payload $official -OutputDirectory "$Root/distribution"
Expand-Archive "$Root/distribution/PSN-Reborn-Windows-x64.zip" "$Root/packaged" -Force
Expand-Archive "$Root/distribution/PSN-Reborn-Windows-x64.zip" "$Root/launcher" -Force
$packaged = Join-Path $Root 'packaged/PSN-Reborn/rpcs3'

foreach ($directory in @($official, $packaged, "$Root/launcher/PSN-Reborn/rpcs3")) {
  $label = if ($directory -eq $official) { 'official' } elseif ($directory -eq $packaged) { 'packaged' } else { 'launcher' }
  Get-ChildItem $directory -Recurse -File | ForEach-Object {
    [pscustomobject]@{ Path=$_.FullName.Substring($directory.Length+1); SHA256=(Get-FileHash $_.FullName).Hash }
  } | Export-Csv "$report/$label-files.csv" -NoTypeInformation
}

function Run-Scenario([string]$Name, [string]$Directory, [string[]]$Arguments = @('--headless', '--installfw', '__PUP__')) {
  $scenario = Join-Path $report $Name
  New-Item -ItemType Directory -Force "$scenario/log" | Out-Null
  New-Item -ItemType Directory -Force "$scenario/home" | Out-Null
  $exe = Join-Path $Directory 'rpcs3.exe'
  $envBefore = Get-ChildItem Env: | Where-Object { $_.Name -match '^(PATH|QT.*|VK.*|APPDATA|LOCALAPPDATA|USERPROFILE|TEMP|TMP|HOMEDRIVE|HOMEPATH)$' } | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Value)" }
  $envBefore | Set-Content "$scenario/environment.txt"
  Set-Content "$scenario/working-directory.txt" $Directory
  New-Item -ItemType Directory -Force "$Directory/log" | Out-Null
  $argumentList = @($Arguments | ForEach-Object { if ($_ -eq '__PUP__') { $pup } else { $_ } })
  $argumentList | ConvertTo-Json | Set-Content "$scenario/arguments.json"
  $commandLine = ($argumentList | ForEach-Object { '"' + $_ + '"' }) -join ' '
  $process = Start-Process $exe -ArgumentList $commandLine -WorkingDirectory $Directory -PassThru -RedirectStandardOutput "$scenario/stdout.log" -RedirectStandardError "$scenario/stderr.log"
  $modules = @{}
  $watch = [Diagnostics.Stopwatch]::StartNew()
  while (!$process.WaitForExit(100)) {
    try {
      foreach ($module in $process.Modules) { $modules[$module.FileName] = $true }
    } catch { $_ | Out-String | Add-Content "$scenario/module-sampling-errors.txt" }
    if ($watch.Elapsed.TotalMinutes -gt 10) {
      $process.Kill($true)
      $process.WaitForExit()
      'Timed out; process terminated by harness.' | Set-Content "$scenario/timeout.txt"
      break
    }
  }
  $modules.Keys | ForEach-Object {
    [pscustomobject]@{Path=$_;SHA256=(Get-FileHash -LiteralPath $_ -ErrorAction SilentlyContinue).Hash}
  } | Export-Csv "$scenario/loaded-modules.csv" -NoTypeInformation
  $process.Refresh()
  "ExitCode: $($process.ExitCode)" | Set-Content "$scenario/result.txt"
  Get-FileHash $exe -Algorithm SHA256 | Format-List | Out-String | Add-Content "$scenario/result.txt"
  foreach ($file in @('dev_flash/vsh/etc/version.txt', 'dev_flash/sys/external/liblv2.sprx')) {
    $path = Join-Path $Directory $file
    if (Test-Path $path) { Get-FileHash $path -Algorithm SHA256 | Format-List | Out-String | Add-Content "$scenario/result.txt" }
  }
  if (Test-Path "$Directory/log/RPCS3.log") { Copy-Item "$Directory/log/RPCS3.log" "$scenario/RPCS3-install.log" }
  foreach ($file in @('dev_flash/vsh/etc/version.txt', 'config/vfs.yml', 'vfs.yml', 'qt.conf', 'portable.txt')) {
    $path = Join-Path $Directory $file
    if (Test-Path -LiteralPath $path) {
      "File: $file" | Add-Content "$scenario/configuration.txt"
      Get-Content -LiteralPath $path | Add-Content "$scenario/configuration.txt"
    } else { "Absent: $file" | Add-Content "$scenario/configuration.txt" }
  }
  $restart = Start-Process $exe -ArgumentList '--headless', '--no-gui' -WorkingDirectory $Directory -PassThru
  if (!$restart.WaitForExit(15000)) {
    'Restart still running at observation boundary; stopped by harness. Not a successful exit.' | Add-Content "$scenario/result.txt"
    $restart.Kill($true)
    $restart.WaitForExit()
  }
  $restart.Refresh()
  "Fresh restart exit code: $($restart.ExitCode)" | Add-Content "$scenario/result.txt"
  if (Test-Path "$Directory/log/RPCS3.log") { Copy-Item "$Directory/log/RPCS3.log" "$scenario/RPCS3-after-restart.log" }
  $scenario
}

$directDir = Join-Path $Root 'direct'
New-Item -ItemType Directory -Force $directDir | Out-Null
Copy-Item "$official/*" $directDir -Recurse -Force
$directResult = Run-Scenario 'direct-official-headless' $directDir @('--headless', '--installfw', '__PUP__')
$guiDir = Join-Path $Root 'direct-gui'
New-Item -ItemType Directory -Force $guiDir | Out-Null
Copy-Item "$official/*" $guiDir -Recurse -Force
$guiResult = Run-Scenario 'direct-official-gui' $guiDir @('--installfw', '__PUP__')
$packagedResult = Run-Scenario 'packaged-copy' $packaged
Get-FileHash "$directDir/rpcs3.exe", "$packaged/rpcs3.exe" -Algorithm SHA256 | Format-List | Set-Content "$report/executable-hashes.txt"
Get-WinEvent -FilterHashtable @{ LogName='Application'; StartTime=(Get-Date).AddMinutes(-20) } -ErrorAction SilentlyContinue |
  Where-Object { $_.Message -match 'rpcs3|0xc0000409|stack|dll' } |
  Format-List TimeCreated,ProviderName,Id,Message | Set-Content "$report/windows-events.txt"
"Direct headless: $directResult`nDirect GUI: $guiResult`nPackaged: $packagedResult`nLauncher scenario: run Rpcs3Service with PSN_FIRMWARE_TEST_ROOT=$Root/launcher/PSN-Reborn and PSN_FIRMWARE_TEST_PUP=$pup" |
  Tee-Object -FilePath $env:GITHUB_STEP_SUMMARY -Append
