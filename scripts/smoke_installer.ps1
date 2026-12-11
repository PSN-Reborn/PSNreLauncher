param([string]$PackageDirectory = 'dist', [string]$LauncherName = 'psn_reborn.exe', [string]$PreviousSetup)
$ErrorActionPreference = 'Stop'
$setup = (Resolve-Path "$PackageDirectory/PSN-Reborn-Setup-x64.exe").Path
$target = Join-Path $env:RUNNER_TEMP ('PSN Reborn Unicode ' + [char]0x6D4B + [char]0x8BD5)
$initialSetup = $setup
$initialLauncher = $LauncherName
if ($PreviousSetup) {
    $initialSetup = (Resolve-Path -LiteralPath $PreviousSetup).Path
    $initialLauncher = 'psn_reborn.exe'
}
$install = Start-Process $initialSetup -ArgumentList "--install `"$target`" --desktop --start-menu" -Wait -PassThru -RedirectStandardOutput "$env:RUNNER_TEMP/install-output.log" -RedirectStandardError "$env:RUNNER_TEMP/install-error.log"
if ($install.ExitCode -ne 0) {
    Get-Content "$env:RUNNER_TEMP/install-error.log"
    throw "Install smoke test failed: $($install.ExitCode)"
}
foreach ($file in @($initialLauncher, 'rpcs3/rpcs3.exe', 'Uninstall.exe', 'installation.json')) {
    if (!(Test-Path "$target/$file")) { throw "Installed file missing: $file" }
}
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\PSNReborn'
if ((Get-ItemProperty $key).InstallLocation -ne $target) { throw 'Uninstall registration missing.' }
$links = @(
    (Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) 'PSN Reborn.lnk'),
    (Join-Path ([Environment]::GetFolderPath('Programs')) 'PSN Reborn.lnk')
)
foreach ($link in $links) { if (!(Test-Path $link)) { throw "Shortcut missing: $link" } }
New-Item -ItemType Directory -Force "$target/rpcs3/dev_hdd0/home/00000001/savedata" | Out-Null
Set-Content "$target/rpcs3/dev_hdd0/home/00000001/savedata/preserve.txt" 'User save sentinel'
$upgrade = Start-Process $setup -ArgumentList "--upgrade `"$target`"" -Wait -PassThru -RedirectStandardOutput "$env:RUNNER_TEMP/upgrade-output.log" -RedirectStandardError "$env:RUNNER_TEMP/upgrade-error.log"
Get-Content "$env:RUNNER_TEMP/upgrade-error.log"
if ($upgrade.ExitCode -ne 0) { throw "Upgrade failed: $($upgrade.ExitCode)" }
if ($PreviousSetup) {
    if ((Test-Path "$target/$initialLauncher") -or !(Test-Path "$target/$LauncherName")) {
        throw 'Upgrade did not replace the published Flutter launcher with the packaged Avalonia launcher.'
    }
    $registration = Get-ItemProperty $key
    if ($registration.DisplayVersion -ne '2.0.0' -or $registration.DisplayIcon -ne (Join-Path $target $LauncherName)) {
        throw 'Upgrade did not update Windows uninstall registration.'
    }
    Write-Output 'Upgraded installed official v0.1.0 to packaged Avalonia 2.0.'
}
if ((Get-Content "$target/rpcs3/dev_hdd0/home/00000001/savedata/preserve.txt") -ne 'User save sentinel') { throw 'Upgrade altered user data.' }
if ($LauncherName -eq 'PSNReborn.Desktop.exe') {
    function Wait-LauncherWindow($process) {
        $deadline = [Diagnostics.Stopwatch]::StartNew()
        do {
            $process.Refresh()
            if ($process.HasExited) { throw "Launcher exited early: $($process.ExitCode)" }
            if ($process.MainWindowTitle -eq 'PSN Reborn') { return }
            Start-Sleep -Milliseconds 200
        } while ($deadline.ElapsedMilliseconds -lt 30000)
        throw 'Installed launcher window did not open.'
    }

    $launcherPath = Join-Path $target $LauncherName
    if ($PreviousSetup) {
        foreach ($link in $links) {
            $shortcutLauncher = Start-Process -FilePath $link -PassThru
            try {
                $null = $shortcutLauncher.Handle
                Wait-LauncherWindow $shortcutLauncher
                $expectedPath = [IO.Path]::GetFullPath($launcherPath)
                if (![string]::Equals($shortcutLauncher.MainModule.FileName, $expectedPath, [StringComparison]::OrdinalIgnoreCase)) {
                    throw "Shortcut launched the wrong executable: $link"
                }
                if (!$shortcutLauncher.CloseMainWindow() -or !$shortcutLauncher.WaitForExit(30000) -or $shortcutLauncher.ExitCode -ne 0) {
                    throw "Launcher started from shortcut did not close cleanly: $link"
                }
            } finally { $shortcutLauncher.Dispose() }
        }
        Write-Output 'Migrated desktop and Start Menu shortcuts launched the updated executable.'
    }
    $launcher = Start-Process $launcherPath -WorkingDirectory $target -PassThru
    try {
        Wait-LauncherWindow $launcher
        $handoff = Start-Process $setup -ArgumentList "--upgrade-after-exit `"$target`" $($launcher.Id)" -PassThru
        try {
            if ($handoff.WaitForExit(1500)) { throw 'Update setup did not wait for the launcher.' }
            if (!$launcher.CloseMainWindow() -or !$launcher.WaitForExit(15000) -or $launcher.ExitCode -ne 0) {
                throw 'Launcher did not close cleanly for update.'
            }
            if (!$handoff.WaitForExit(60000) -or $handoff.ExitCode -ne 0) { throw 'Update handoff failed.' }
            $restarted = @(Get-Process -Name 'PSNReborn.Desktop' | Where-Object { $_.Path -eq $launcherPath })
            if ($restarted.Count -ne 1) { throw 'Update setup did not restart exactly one launcher.' }
            try {
                $updated = $restarted[0]
                # Keep the native handle open so ExitCode is still available after exit.
                $null = $updated.Handle
                Wait-LauncherWindow $updated
                if (!$updated.CloseMainWindow() -and !$updated.HasExited) { throw 'Could not request updated launcher window close.' }
                if (!$updated.WaitForExit(30000)) { throw 'Updated launcher did not close within 30 seconds.' }
                if ($updated.ExitCode -ne 0) { throw "Updated launcher exit code: $($updated.ExitCode)." }
            } finally { $restarted[0].Dispose() }
        } finally { $handoff.Dispose() }
    } finally { $launcher.Dispose() }
    if ((Get-Content "$target/rpcs3/dev_hdd0/home/00000001/savedata/preserve.txt") -ne 'User save sentinel') {
        throw 'Update handoff altered user data.'
    }
    foreach ($entry in (Get-Content "$target/installation.json" -Raw | ConvertFrom-Json).Files) {
        if ((Get-FileHash -LiteralPath (Join-Path $target $entry.Path) -Algorithm SHA256).Hash -ne $entry.Sha256) {
            throw "Update handoff ownership mismatch: $($entry.Path)"
        }
    }
    Write-Output 'Setup handoff waited for launcher exit, upgraded, restarted launcher, and preserved saves and ownership.'
}
# A locked owned file must force rollback after earlier files have moved.
$before = Get-Content "$target/installation.json" -Raw | ConvertFrom-Json
$locked = [IO.File]::Open((Join-Path $target $before.Files[-1].Path), 'Open', 'Read', 'Read')
try {
    $failed = Start-Process $setup -ArgumentList "--upgrade `"$target`"" -Wait -PassThru -RedirectStandardOutput "$env:RUNNER_TEMP/rollback-output.log" -RedirectStandardError "$env:RUNNER_TEMP/rollback-error.log"
    if ($failed.ExitCode -eq 0) { throw 'Locked-file upgrade unexpectedly succeeded.' }
} finally { $locked.Dispose() }
foreach ($entry in $before.Files) {
    if ((Get-FileHash (Join-Path $target $entry.Path) -Algorithm SHA256).Hash -ne $entry.Sha256) { throw "Rollback failed: $($entry.Path)" }
}
$remove = Start-Process $setup -ArgumentList "--remove `"$target`"" -Wait -PassThru -RedirectStandardOutput "$env:RUNNER_TEMP/remove-output.log" -RedirectStandardError "$env:RUNNER_TEMP/remove-error.log"
Get-Content "$env:RUNNER_TEMP/remove-error.log"
if ($remove.ExitCode -ne 0) { throw "Uninstall smoke test failed: $($remove.ExitCode)" }
if (Test-Path "$target/$LauncherName") { throw 'Launcher was not removed.' }
if (!(Test-Path "$target/rpcs3/dev_hdd0/home/00000001/savedata/preserve.txt")) { throw 'Personal data was deleted.' }
if (Test-Path $key) { throw 'Uninstall registration was not removed.' }
foreach ($link in $links) { if (Test-Path $link) { throw "Shortcut was not removed: $link" } }
'Installer smoke test passed: complete payload, Unicode path, registration, shortcuts, uninstall, save preservation.' | Tee-Object -FilePath "$env:GITHUB_STEP_SUMMARY" -Append
