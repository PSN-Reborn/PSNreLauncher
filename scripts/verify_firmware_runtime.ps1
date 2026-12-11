param(
    [Parameter(Mandatory = $true)][string]$EmulatorDirectory,
    [switch]$KeepPupForServiceTest
)
$ErrorActionPreference = 'Stop'
$diagnostics = Join-Path $env:RUNNER_TEMP 'firmware-runtime'
New-Item -ItemType Directory -Force $diagnostics | Out-Null
$pup = Join-Path $env:RUNNER_TEMP 'PS3UPDAT.PUP'
$process = $null
try {
    $page = (Invoke-WebRequest 'https://www.playstation.com/en-us/support/hardware/ps3/system-software/').Content
    $links = [regex]::Matches($page, 'href\s*=\s*["''](https?://[^"''<>\s]+/PS3UPDAT\.PUP)["'']', [Text.RegularExpressions.RegexOptions]::IgnoreCase)
    $urls = @($links | ForEach-Object {
        $uri = [uri]$_.Groups[1].Value
        if ($uri.Host -match '^dus\d{2}\.ps3\.update\.playstation\.net$' -and
            $uri.AbsolutePath.StartsWith('/update/ps3/image/') -and
            !$uri.UserInfo -and !$uri.Query -and $uri.IsDefaultPort) {
            $uri.AbsoluteUri
        }
    } | Select-Object -Unique)
    if ($urls.Count -ne 1) { throw 'Sony firmware link is missing or ambiguous.' }
    Set-Content "$diagnostics/source.txt" $urls[0]
    Invoke-WebRequest $urls[0] -MaximumRedirection 0 -OutFile $pup
    $stream = [IO.File]::OpenRead($pup)
    try {
        $magic = [byte[]]::new(8)
        if ($stream.Length -lt 48 -or $stream.Read($magic, 0, 8) -ne 8 -or
            [Convert]::ToHexString($magic) -ne '5343455546000000') {
            throw 'Downloaded file is not a complete PUP header.'
        }
    } finally { $stream.Dispose() }
    Get-FileHash $pup -Algorithm SHA256 | Format-List | Out-File "$diagnostics/firmware-hash.txt"
    $exe = Join-Path $EmulatorDirectory 'rpcs3.exe'
    New-Item -ItemType Directory -Force (Join-Path $EmulatorDirectory 'log') | Out-Null
    $process = Start-Process $exe -ArgumentList "--headless --installfw `"$pup`"" -WorkingDirectory $EmulatorDirectory -PassThru -RedirectStandardOutput "$diagnostics/stdout.log" -RedirectStandardError "$diagnostics/stderr.log"
    if (!$process.WaitForExit(600000)) { throw 'RPCS3 firmware installation exceeded ten minutes.' }
    $process.Refresh()
    $version = Join-Path $EmulatorDirectory 'dev_flash/vsh/etc/version.txt'
    $module = Join-Path $EmulatorDirectory 'dev_flash/sys/external/liblv2.sprx'
    if (!(Test-Path $version) -or !(Test-Path $module) -or
        (Get-Item $module).Length -eq 0 -or (Get-Content $version -Raw) -notmatch 'release:\d{2}\.\d{4}:') {
        throw "Installed firmware verification failed. RPCS3 exit code: $($process.ExitCode)."
    }
    if ($process.ExitCode -ne 0 -and $process.ExitCode -ne -1073740791 -and $process.ExitCode -ne 3221226505) {
        Copy-Item $version "$diagnostics/installed-version.txt"
        throw "RPCS3 exited with code $($process.ExitCode) after firmware file validation."
    }
    if ($process.ExitCode -ne 0) {
        "RPCS3 reported known teardown code $($process.ExitCode) after verified firmware extraction." |
            Tee-Object -FilePath $env:GITHUB_STEP_SUMMARY -Append
    }
    Copy-Item $version "$diagnostics/installed-version.txt"
    'Official Sony PUP installed and RPCS3 firmware files verified.' | Tee-Object -FilePath $env:GITHUB_STEP_SUMMARY -Append
} catch {
    $_ | Out-String | Set-Content "$diagnostics/failure.txt"
    throw
} finally {
    if ($process -and !$process.HasExited) { $process.Kill($true); $process.WaitForExit() }
    $nativeLog = Join-Path $EmulatorDirectory 'log/RPCS3.log'
    if (Test-Path $nativeLog) {
        Copy-Item $nativeLog "$diagnostics/RPCS3.log"
    }
    if (!$KeepPupForServiceTest -and (Test-Path $pup)) { Remove-Item $pup -Force }
}
