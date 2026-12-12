param([Parameter(Mandatory = $true)][string]$PackageDirectory, [string]$FirmwarePup)
$ErrorActionPreference = 'Stop'

function Test-Window([string]$Executable, [string]$Title, [scriptblock]$Exercise) {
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
        if ($Exercise) { & $Exercise $process.MainWindowHandle }
        if (!$process.CloseMainWindow() -or !$process.WaitForExit(15000)) { throw "$Title did not close normally." }
        if ($process.ExitCode -ne 0) { throw "$Title exited with code $($process.ExitCode)." }
        Write-Output "Opened '$Title' from packaged executable and closed it with exit code 0."
    } finally {
        $process.Dispose()
    }
}

function Find-Control($window, $type, [string]$name) {
    $conditions = [Windows.Automation.Condition[]]@(
        [Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ControlTypeProperty, $type),
        [Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::NameProperty, $name)
    )
    $condition = [Windows.Automation.AndCondition]::new($conditions)
    $deadline = [Diagnostics.Stopwatch]::StartNew()
    do {
        $controls = $window.FindAll([Windows.Automation.TreeScope]::Descendants, $condition)
        foreach ($control in $controls) {
            if (!$control.Current.IsOffscreen) { return $control }
        }
        Start-Sleep -Milliseconds 200
    } while ($deadline.Elapsed.TotalSeconds -lt 10)
    throw "Visible control not found: $name"
}

function Invoke-LauncherButton($window, [string]$name) {
    $button = Find-Control $window ([Windows.Automation.ControlType]::Button) $name
    $button.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
}

function Read-LauncherFrame($window) {
    $bounds = $window.Current.BoundingRectangle
    $bitmap = [Drawing.Bitmap]::new([int]$bounds.Width, [int]$bounds.Height)
    try {
        $graphics = [Drawing.Graphics]::FromImage($bitmap)
        try { $graphics.CopyFromScreen([int]$bounds.X, [int]$bounds.Y, 0, 0, $bitmap.Size) }
        finally { $graphics.Dispose() }
        $png = [IO.MemoryStream]::new()
        try {
            $bitmap.Save($png, [Drawing.Imaging.ImageFormat]::Png)
            return ,$png.ToArray()
        } finally { $png.Dispose() }
    } finally { $bitmap.Dispose() }
}

function Save-LauncherScreenshot($window, [string]$path, [string]$previousPath) {
    # UI Automation can see the new page before Avalonia presents its frame.
    $previousHash = if ($previousPath) { (Get-FileHash -LiteralPath $previousPath).Hash }
    $lastHash = $null
    $deadline = [Diagnostics.Stopwatch]::StartNew()
    $sha256 = [Security.Cryptography.SHA256]::Create()
    try {
        do {
            Start-Sleep -Milliseconds 250
            $frame = Read-LauncherFrame $window
            $hash = [BitConverter]::ToString($sha256.ComputeHash($frame)).Replace('-', '')
            if ($hash -eq $lastHash -and $hash -ne $previousHash) {
                [IO.File]::WriteAllBytes($path, $frame)
                return
            }
            $lastHash = $hash
        } while ($deadline.Elapsed.TotalSeconds -lt 10)
    } finally { $sha256.Dispose() }
    throw "Launcher did not present a distinct, stable frame for $path."
}

function Get-ThemePicker($window) {
    Find-Control $window ([Windows.Automation.ControlType]::ComboBox) 'Theme'
}

function Fit-LauncherWindow($handle) {
    $workArea = [Windows.Forms.Screen]::FromHandle($handle).WorkingArea
    if (![PsnSmoke.WindowPlacement]::MoveWindow($handle, $workArea.X, $workArea.Y,
            [Math]::Min(1120, $workArea.Width), [Math]::Min(760, $workArea.Height), $true)) {
        throw 'Could not fit launcher inside desktop work area.'
    }
}

function Select-LauncherTheme($window, [string]$name) {
    $picker = Get-ThemePicker $window
    $dropdown = $picker.GetCurrentPattern([Windows.Automation.ExpandCollapsePattern]::Pattern)
    $dropdown.Expand()
    $option = Find-Control $picker ([Windows.Automation.ControlType]::ListItem) $name
    $option.GetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern).Select()
    if ($dropdown.Current.ExpandCollapseState -eq [Windows.Automation.ExpandCollapseState]::Expanded) {
        $dropdown.Collapse()
    }
}

function Assert-LauncherTheme($window, [string]$name, [string]$surfaceColor, [string]$screenshot) {
    $mode = $name.ToLowerInvariant()
    $null = Find-Control $window ([Windows.Automation.ControlType]::Text) "Theme: $mode"
    $picker = Get-ThemePicker $window
    $selection = $picker.GetCurrentPattern([Windows.Automation.ValuePattern]::Pattern).Current.Value
    if ($selection -ne $name) { throw "Theme picker shows '$selection'; expected '$name'." }

    Save-LauncherScreenshot $window $screenshot
    $frame = [Drawing.Bitmap]::new($screenshot)
    try {
        # Sample the blank right page margin, away from the scrollbar and content.
        $actual = $frame.GetPixel($frame.Width - 30, 100)
        $expected = [Drawing.ColorTranslator]::FromHtml($surfaceColor)
        if ($actual.ToArgb() -ne $expected.ToArgb()) {
            throw "Theme '$name' surface was #$($actual.ToArgb().ToString('X8')); expected $surfaceColor."
        }
    } finally { $frame.Dispose() }
    Write-Output "Theme picker shows $name and Settings renders surface $surfaceColor."
}

$root = (Resolve-Path -LiteralPath $PackageDirectory).Path
$extract = Join-Path $env:RUNNER_TEMP ('PSN UI ' + [char]0x6D4B + [char]0x8BD5 + ' ' + [guid]::NewGuid().ToString('N'))
Expand-Archive -LiteralPath (Join-Path $root 'PSN-Reborn-Windows-x64.zip') -DestinationPath $extract
$launcher = Join-Path $extract 'PSN-Reborn/PSNReborn.Desktop.exe'
$screens = New-Item -ItemType Directory -Force -Path "$env:RUNNER_TEMP/rewrite-ui"
$rpcs3 = $null
try {
    Test-Window $launcher 'PSN Reborn' {
        param($handle)
        Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing, System.Windows.Forms
        Add-Type -Namespace PsnSmoke -Name WindowPlacement -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("user32.dll", SetLastError = true)]
public static extern bool MoveWindow(System.IntPtr window, int x, int y, int width, int height, bool repaint);
'@
        Fit-LauncherWindow $handle
        $window = [Windows.Automation.AutomationElement]::FromHandle($handle)
        $button = [Windows.Automation.ControlType]::Button
        $finishSetup = Find-Control $window $button 'Finish setup'
        if ($finishSetup.Current.IsEnabled) { throw 'Setup can finish without firmware.' }
        Write-Output 'First-run Setup was shown without firmware and kept Finish setup disabled.'
        $null = Find-Control $window $button 'Download from Sony'
        $deferSetup = Find-Control $window $button 'Set up later'
        if ($deferSetup.Current.BoundingRectangle.Bottom -gt $window.Current.BoundingRectangle.Bottom) {
            throw 'Setup footer extends beyond the desktop viewport.'
        }
        Save-LauncherScreenshot $window (Join-Path $screens.FullName 'Avalonia-setup.png')
        Invoke-LauncherButton $window 'Set up later'
        $null = Find-Control $window $button 'Check for updates'
        Save-LauncherScreenshot $window (Join-Path $screens.FullName 'Avalonia-home.png') (Join-Path $screens.FullName 'Avalonia-setup.png')
        Invoke-LauncherButton $window 'Games'
        $null = Find-Control $window $button 'Import PKG / ISO / RAP'
        Save-LauncherScreenshot $window (Join-Path $screens.FullName 'Avalonia-games.png') (Join-Path $screens.FullName 'Avalonia-home.png')
        Invoke-LauncherButton $window 'Firmware'
        $null = Find-Control $window $button 'Download from Sony'
        Save-LauncherScreenshot $window (Join-Path $screens.FullName 'Avalonia-firmware.png') (Join-Path $screens.FullName 'Avalonia-games.png')
        Invoke-LauncherButton $window 'Downloads'
        $null = Find-Control $window ([Windows.Automation.ControlType]::Text) 'No downloads yet.'
        Save-LauncherScreenshot $window (Join-Path $screens.FullName 'Avalonia-downloads.png') (Join-Path $screens.FullName 'Avalonia-firmware.png')
        Invoke-LauncherButton $window 'Settings'
        $null = Find-Control $window ([Windows.Automation.ControlType]::ComboBox) 'Theme'
        Save-LauncherScreenshot $window (Join-Path $screens.FullName 'Avalonia-settings.png') (Join-Path $screens.FullName 'Avalonia-downloads.png')
        Invoke-LauncherButton $window 'About'
        $null = Find-Control $window $button 'Open project page'
        if (![PsnSmoke.WindowPlacement]::MoveWindow($handle, 0, 0, 700, 550, $true)) {
            throw 'Could not resize launcher for compact navigation.'
        }
        Invoke-LauncherButton $window 'Home'
        $null = Find-Control $window ([Windows.Automation.ControlType]::Text) 'PSN Reborn'
        Save-LauncherScreenshot $window (Join-Path $screens.FullName 'Avalonia-home-compact.png')
        Invoke-LauncherButton $window 'Settings'
        Select-LauncherTheme $window 'Light'
        Assert-LauncherTheme $window 'Light' '#FAF6FC' (Join-Path $screens.FullName 'theme-light.png')
        Select-LauncherTheme $window 'Dark'
        Assert-LauncherTheme $window 'Dark' '#141218' (Join-Path $screens.FullName 'theme-dark.png')
    }
    Test-Window $launcher 'PSN Reborn' {
        param($handle)
        Fit-LauncherWindow $handle
        $window = [Windows.Automation.AutomationElement]::FromHandle($handle)
        Invoke-LauncherButton $window 'Set up later'
        Invoke-LauncherButton $window 'Settings'
        Assert-LauncherTheme $window 'Dark' '#141218' (Join-Path $screens.FullName 'theme-dark-restarted.png')
        Write-Output 'Packaged launcher restored Dark theme after normal exit and restart.'
        Select-LauncherTheme $window 'System'
        $null = Find-Control $window ([Windows.Automation.ControlType]::Text) 'Theme: system'
        Write-Output 'Theme picker switched back to System.'
    }
    $setupTitle = 'Install PSN Reborn'
    if (Test-Path 'HKCU:/Software/Microsoft/Windows/CurrentVersion/Uninstall/PSNReborn') {
        $setupTitle = 'Upgrade PSN Reborn'
    }
    Test-Window (Join-Path $root 'PSN-Reborn-Setup-x64.exe') $setupTitle

    $emulator = Join-Path $extract 'PSN-Reborn/rpcs3'
    if ($FirmwarePup) {
        & "$PSScriptRoot/install_firmware_windows_ui.ps1" -EmulatorDirectory $emulator -Pup (Resolve-Path $FirmwarePup).Path -DiagnosticsDirectory "$env:RUNNER_TEMP/rewrite-ui"
        Test-Window $launcher 'PSN Reborn' {
            param($handle)
            $window = [Windows.Automation.AutomationElement]::FromHandle($handle)
            Invoke-LauncherButton $window 'Check files'
            $null = Find-Control $window ([Windows.Automation.ControlType]::Text) 'Firmware 04.9300 files detected.'
            $finishSetup = Find-Control $window ([Windows.Automation.ControlType]::Button) 'Finish setup'
            if (!$finishSetup.Current.IsEnabled) { throw 'Setup cannot finish after firmware detection.' }
        }
        Write-Output 'Fresh packaged launcher recognized firmware 04.9300 after GUI install.'
    }
    $start = New-Object Diagnostics.ProcessStartInfo
    $start.FileName = Join-Path $emulator 'rpcs3.exe'
    $start.WorkingDirectory = $emulator
    $start.Arguments = '--headless --version'
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $rpcs3 = [Diagnostics.Process]::Start($start)
    $output = $rpcs3.StandardOutput.ReadToEndAsync()
    $errors = $rpcs3.StandardError.ReadToEndAsync()
    if (!$rpcs3.WaitForExit(30000)) { throw "Packaged RPCS3 version command timed out (PID $($rpcs3.Id))." }
    if (![Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($output, $errors), 5000)) {
        throw 'Packaged RPCS3 did not close its output streams.'
    }
    Write-Output $output.Result $errors.Result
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
