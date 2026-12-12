param(
    [Parameter(Mandatory)][string]$EmulatorDirectory,
    [Parameter(Mandatory)][string]$Pup,
    [Parameter(Mandatory)][string]$DiagnosticsDirectory
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms
$element = [Windows.Automation.AutomationElement]
$type = [Windows.Automation.ControlType]
Add-Type -Namespace PsnSmoke -Name FirmwareInput -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern bool SetForegroundWindow(System.IntPtr window);
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern System.IntPtr GetForegroundWindow();
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern bool SetCursorPos(int x, int y);
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern void mouse_event(uint flags, uint x, uint y, uint data, System.UIntPtr extra);
'@

function Find-Rpcs3Control($root, [string[]]$names, $controlType, [int]$seconds = 30) {
    $nameConditions = [Windows.Automation.Condition[]]@($names | ForEach-Object {
        [Windows.Automation.PropertyCondition]::new($element::NameProperty, $_)
    })
    $nameCondition = $nameConditions[0]
    if ($nameConditions.Count -gt 1) {
        $nameCondition = [Windows.Automation.OrCondition]::new($nameConditions)
    }
    $conditions = [Windows.Automation.Condition[]]@(
        [Windows.Automation.PropertyCondition]::new($element::ProcessIdProperty, $process.Id),
        $nameCondition,
        [Windows.Automation.PropertyCondition]::new($element::ControlTypeProperty, $controlType)
    )
    $condition = [Windows.Automation.AndCondition]::new($conditions)
    $deadline = [Diagnostics.Stopwatch]::StartNew()
    do {
        if ($process.HasExited) { throw "RPCS3 exited while waiting for '$($names -join ', ')': $($process.ExitCode)." }
        $control = $root.FindFirst([Windows.Automation.TreeScope]::Descendants, $condition)
        if ($control -and $control.Current.IsEnabled) { return $control }
        Start-Sleep -Milliseconds 200
    } while ($deadline.Elapsed.TotalSeconds -lt $seconds)
    throw "RPCS3 control not found: $($names -join ', ')"
}

function Invoke-Control($control) {
    $control.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
}

function Click-Rpcs3Control($control) {
    $point = $control.GetClickablePoint()
    if (![PsnSmoke.FirmwareInput]::SetCursorPos([int]$point.X, [int]$point.Y)) {
        throw "Could not point to RPCS3 control: $($control.Current.Name)"
    }
    [PsnSmoke.FirmwareInput]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero)
    [PsnSmoke.FirmwareInput]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)
}

function Read-Rpcs3LogTail([string]$path) {
    if (!(Test-Path -LiteralPath $path)) { return '' }
    # Allow RPCS3 to keep writing while the smoke reads its log.
    $share = [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete
    $stream = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, $share)
    try {
        $stream.Position = [Math]::Max(0L, $stream.Length - 65536L)
        $reader = [IO.StreamReader]::new($stream)
        try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
    } finally { $stream.Dispose() }
}

$logDirectory = New-Item -ItemType Directory -Force (Join-Path $EmulatorDirectory 'log')
$logPath = Join-Path $logDirectory.FullName 'RPCS3.log'
$configDirectory = New-Item -ItemType Directory -Force (Join-Path $EmulatorDirectory 'config')
$configPath = Join-Path $configDirectory.FullName 'config.yml'
if (Test-Path -LiteralPath $configPath) { throw 'Firmware smoke requires a fresh RPCS3 configuration.' }
# RPCS3 boots firmware modules to build its cache after Success!. The hosted
# Windows runner has no usable OpenGL context. Cubeb also fails to initialize
# on this runner and falls back to a backend that reports an invalid layout.
Set-Content -LiteralPath $configPath -Value @(
    'Video:',
    '  Renderer: "Null"',
    'Audio:',
    '  Renderer: "XAudio2"',
    '  Audio Channel Layout: "Stereo"'
) -Encoding Ascii
$start = [Diagnostics.ProcessStartInfo]::new((Join-Path $EmulatorDirectory 'rpcs3.exe'))
$start.WorkingDirectory = $EmulatorDirectory
$start.UseShellExecute = $false
$process = [Diagnostics.Process]::Start($start)
try {
    $null = $process.Handle
    $desktop = $element::RootElement
    $welcome = Find-Rpcs3Control $desktop @('Welcome to RPCS3', 'Experimental Build Warning') $type::Window
    if ($welcome.Current.Name -eq 'Experimental Build Warning') {
        $null = [PsnSmoke.FirmwareInput]::SetForegroundWindow([IntPtr]$welcome.Current.NativeWindowHandle)
        Click-Rpcs3Control (Find-Rpcs3Control $welcome 'Yes' $type::Button)
        $welcome = Find-Rpcs3Control $desktop 'Welcome to RPCS3' $type::Window
    }
    $agreement = Find-Rpcs3Control $welcome 'I have read the Quickstart guide' $type::CheckBox
    $null = [PsnSmoke.FirmwareInput]::SetForegroundWindow([IntPtr]$welcome.Current.NativeWindowHandle)
    # Qt enables Continue on the clicked signal, which UIA Toggle does not emit.
    Click-Rpcs3Control $agreement
    Click-Rpcs3Control (Find-Rpcs3Control $welcome 'Continue' $type::Button)

    $fileMenu = Find-Rpcs3Control $desktop 'File' $type::MenuItem 60
    $pattern = $null
    if ($fileMenu.TryGetCurrentPattern([Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$pattern)) {
        $pattern.Expand()
    } else {
        Invoke-Control $fileMenu
    }
    Click-Rpcs3Control (Find-Rpcs3Control $desktop 'Install Firmware' $type::MenuItem)

    $picker = Find-Rpcs3Control $desktop 'Select PS3UPDAT.PUP To Install' $type::Window
    $pickerHandle = [IntPtr]$picker.Current.NativeWindowHandle
    $null = [PsnSmoke.FirmwareInput]::SetForegroundWindow($pickerHandle)
    if ($pickerHandle -eq [IntPtr]::Zero -or [PsnSmoke.FirmwareInput]::GetForegroundWindow() -ne $pickerHandle) {
        throw 'Firmware picker did not receive keyboard focus.'
    }
    # The English Windows picker exposes duplicate filename panes through UIA.
    # Use its File name keyboard mnemonic instead of guessing which is clickable.
    [Windows.Forms.SendKeys]::SendWait('%n')
    [Windows.Forms.Clipboard]::SetText($Pup)
    [Windows.Forms.SendKeys]::SendWait('^a^v{ENTER}')

    $success = Find-Rpcs3Control $desktop 'Success!' $type::Window 180
    Click-Rpcs3Control (Find-Rpcs3Control $success 'OK' $type::Button)
    Write-Output 'RPCS3 GUI reported successful firmware installation.'

    # RPCS3 starts cache generation after dismissing Success!. Let its worker
    # finish before closing; exiting during startup races the SPRX loader.
    $cacheTimer = [Diagnostics.Stopwatch]::StartNew()
    $cacheFinished = $false
    do {
        if ($process.HasExited) { throw "RPCS3 exited during firmware cache generation: $($process.ExitCode)." }
        $logTail = Read-Rpcs3LogTail $logPath
        if ($logTail -match 'Unhandled Win32 exception|Thread terminated due to fatal error|Creating firmware cache failed:') {
            throw 'RPCS3 reported an error while generating the firmware cache.'
        }
        if ($logTail -match 'All threads have been stopped\.') { $cacheFinished = $true; break }
        Start-Sleep -Seconds 1
    } while ($cacheTimer.Elapsed.TotalMinutes -lt 5)
    if (!$cacheFinished) { throw 'RPCS3 firmware cache did not finish within five minutes.' }
    Write-Output 'RPCS3 firmware cache finished.'

    $process.Refresh()
    if (!$process.CloseMainWindow()) { throw 'Could not request a normal RPCS3 GUI exit.' }
    if (!$process.WaitForExit(60000)) { throw 'RPCS3 GUI did not close normally.' }
    if ($process.ExitCode -ne 0) { throw "RPCS3 GUI exited with code $($process.ExitCode)." }
    Write-Output 'RPCS3 GUI exited with code 0.'
} catch {
    try {
        Read-Rpcs3LogTail $logPath | Set-Content -LiteralPath (Join-Path $DiagnosticsDirectory 'rpcs3-log-tail.txt')
    } catch {
        Write-Warning "Could not collect RPCS3 log: $_"
    }
    try {
        if (!$process.HasExited -and $desktop) {
            $windows = $desktop.FindAll([Windows.Automation.TreeScope]::Children,
                [Windows.Automation.PropertyCondition]::new($element::ProcessIdProperty, $process.Id))
            foreach ($window in $windows) {
                $window.FindAll([Windows.Automation.TreeScope]::Subtree, [Windows.Automation.Condition]::TrueCondition) |
                    ForEach-Object { "$($_.Current.ControlType.ProgrammaticName) [$($_.Current.AutomationId)] $($_.Current.Name)" } |
                    Add-Content (Join-Path $DiagnosticsDirectory 'gui-controls.txt')
            }
        }
    } catch {
        Write-Warning "Could not collect RPCS3 window controls: $_"
    }
    throw
} finally {
    $process.Dispose()
}
