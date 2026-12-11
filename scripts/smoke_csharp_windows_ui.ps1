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
Test-Window (Join-Path $extract 'PSN-Reborn/PSNReborn.Desktop.exe') 'PSN Reborn'
Test-Window (Join-Path $root 'PSN-Reborn-Setup-x64.exe') 'Install PSN Reborn'
