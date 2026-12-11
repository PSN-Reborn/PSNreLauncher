param([string]$PackageDirectory = 'dist', [string]$LauncherName = 'psn_reborn.exe')
$ErrorActionPreference = 'Stop'
$setup = (Resolve-Path "$PackageDirectory/PSN-Reborn-Setup-x64.exe").Path
$target = Join-Path $env:RUNNER_TEMP ('PSN Reborn Unicode ' + [char]0x6D4B + [char]0x8BD5)
$install = Start-Process $setup -ArgumentList "--install `"$target`" --desktop --start-menu" -Wait -PassThru -RedirectStandardOutput "$env:RUNNER_TEMP/install-output.log" -RedirectStandardError "$env:RUNNER_TEMP/install-error.log"
if ($install.ExitCode -ne 0) {
    Get-Content "$env:RUNNER_TEMP/install-error.log"
    throw "Install smoke test failed: $($install.ExitCode)"
}
foreach ($file in @($LauncherName, 'rpcs3/rpcs3.exe', 'Uninstall.exe', 'installation.json')) {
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
if ((Get-Content "$target/rpcs3/dev_hdd0/home/00000001/savedata/preserve.txt") -ne 'User save sentinel') { throw 'Upgrade altered user data.' }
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
