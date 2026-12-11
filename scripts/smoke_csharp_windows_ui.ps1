param([Parameter(Mandatory = $true)][string]$PackageDirectory)
$ErrorActionPreference = 'Stop'

function Test-Window([string]$Executable, [string]$Title) {
    $process = Start-Process -FilePath $Executable -WorkingDirectory (Split-Path -Parent $Executable) -PassThru
    try {
        if (!$process.WaitForInputIdle(30000)) { throw "$Title did not initialize its UI." }
        $deadline = [Diagnostics.Stopwatch]::StartNew()
        do {
            $process.Refresh()
            if ($process.HasExited) { throw "$Title exited before its window appeared: $($process.ExitCode)" }
            if ($process.MainWindowHandle -ne [IntPtr]::Zero -and $process.MainWindowTitle -eq $Title) { break }
            Start-Sleep -Milliseconds 200
        } while ($deadline.ElapsedMilliseconds -lt 30000)
        if ($process.MainWindowHandle -eq [IntPtr]::Zero -or $process.MainWindowTitle -ne $Title) {
            throw "Expected window '$Title'; saw '$($process.MainWindowTitle)'."
        }
        if (!$process.CloseMainWindow() -or !$process.WaitForExit(15000)) { throw "$Title did not close normally." }
        if ($process.ExitCode -ne 0) { throw "$Title exited with code $($process.ExitCode)." }
        Write-Output "Opened '$Title' from packaged executable and closed it with exit code 0."
    } finally {
        $process.Dispose()
    }
}

$root = (Resolve-Path -LiteralPath $PackageDirectory).Path
$extract = Join-Path $env:RUNNER_TEMP ('PSN UI ' + [char]0x6D4B + [char]0x8BD5 + ' ' + [guid]::NewGuid().ToString('N'))
Expand-Archive -LiteralPath (Join-Path $root 'PSN-Reborn-Windows-x64.zip') -DestinationPath $extract
$rpcs3 = $null
try {
    Test-Window (Join-Path $extract 'PSN-Reborn/PSNReborn.Desktop.exe') 'PSN Reborn'
    Test-Window (Join-Path $root 'PSN-Reborn-Setup-x64.exe') 'Install PSN Reborn'

    $emulator = Join-Path $extract 'PSN-Reborn/rpcs3'
    $stdout = Join-Path $extract 'rpcs3-stdout.log'
    $stderr = Join-Path $extract 'rpcs3-stderr.log'
    $rpcs3 = Start-Process -FilePath (Join-Path $emulator 'rpcs3.exe') -WorkingDirectory $emulator `
        -ArgumentList '--headless', '--version' -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    if (!$rpcs3.WaitForExit(30000)) { throw "Packaged RPCS3 version command timed out (PID $($rpcs3.Id))." }
    Get-Content -LiteralPath $stdout, $stderr
    if ($rpcs3.ExitCode -ne 0) { throw "Packaged RPCS3 version command exited with code $($rpcs3.ExitCode)." }
    Write-Output 'Packaged RPCS3 version command exited with code 0 from a Unicode path.'
} finally {
    if (!$rpcs3 -or $rpcs3.HasExited) {
        $removed = $false
        for ($attempt = 0; $attempt -lt 20 -and !$removed; $attempt++) {
            try {
                Remove-Item -LiteralPath $extract -Recurse -Force -ErrorAction Stop
                $removed = $true
            } catch {
                Start-Sleep -Milliseconds 500
            }
        }
        if (!$removed) {
            Write-Warning "Packaged RPCS3 left a child file open; retaining smoke directory for runner cleanup: $extract"
        }
    }
    if ($rpcs3) { $rpcs3.Dispose() }
}
