param(
    [Parameter(Mandatory)][string]$EmulatorDirectory,
    [Parameter(Mandatory)][string]$Pup,
    [Parameter(Mandatory)][string]$DiagnosticsDirectory
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms
$element = [Windows.Automation.AutomationElement]
$type = [Windows.Automation.ControlType]

function Find-Rpcs3Control($root, [string]$name, $controlType, [int]$seconds = 30) {
    $conditions = [Windows.Automation.Condition[]]@(
        [Windows.Automation.PropertyCondition]::new($element::ProcessIdProperty, $process.Id),
        [Windows.Automation.PropertyCondition]::new($element::NameProperty, $name),
        [Windows.Automation.PropertyCondition]::new($element::ControlTypeProperty, $controlType)
    )
    $condition = [Windows.Automation.AndCondition]::new($conditions)
    $deadline = [Diagnostics.Stopwatch]::StartNew()
    do {
        if ($process.HasExited) { throw "RPCS3 exited while waiting for '$name': $($process.ExitCode)." }
        $control = $root.FindFirst([Windows.Automation.TreeScope]::Descendants, $condition)
        if ($control -and $control.Current.IsEnabled) { return $control }
        Start-Sleep -Milliseconds 200
    } while ($deadline.Elapsed.TotalSeconds -lt $seconds)
    throw "RPCS3 control not found: $name"
}

function Invoke-Control($control) {
    $control.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
}

$start = [Diagnostics.ProcessStartInfo]::new((Join-Path $EmulatorDirectory 'rpcs3.exe'))
$start.WorkingDirectory = $EmulatorDirectory
$start.UseShellExecute = $false
$process = [Diagnostics.Process]::Start($start)
try {
    $null = $process.Handle
    $desktop = $element::RootElement
    $welcome = Find-Rpcs3Control $desktop 'Welcome to RPCS3' $type::Window
    $agreement = Find-Rpcs3Control $welcome 'I have read the Quickstart guide' $type::CheckBox
    # RPCS3 enables Continue on Qt's clicked signal. UIA Toggle changes the
    # check state without sending that signal, so use normal keyboard input.
    $agreement.SetFocus()
    [Windows.Forms.SendKeys]::SendWait(' ')
    Invoke-Control (Find-Rpcs3Control $welcome 'Continue' $type::Button)

    $fileMenu = Find-Rpcs3Control $desktop 'File' $type::MenuItem 60
    $pattern = $null
    if ($fileMenu.TryGetCurrentPattern([Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$pattern)) {
        $pattern.Expand()
    } else {
        Invoke-Control $fileMenu
    }
    Invoke-Control (Find-Rpcs3Control $desktop 'Install Firmware' $type::MenuItem)

    $picker = Find-Rpcs3Control $desktop 'Select PS3UPDAT.PUP To Install' $type::Window
    $fileName = $picker.FindFirst([Windows.Automation.TreeScope]::Descendants,
        [Windows.Automation.PropertyCondition]::new($element::AutomationIdProperty, '1148'))
    if (!$fileName) { throw 'Firmware picker file name field not found.' }
    $fileName.GetCurrentPattern([Windows.Automation.ValuePattern]::Pattern).SetValue($Pup)
    Invoke-Control (Find-Rpcs3Control $picker 'Open' $type::Button)

    $success = Find-Rpcs3Control $desktop 'Success!' $type::Window 180
    Invoke-Control (Find-Rpcs3Control $success 'OK' $type::Button)
    $process.Refresh()
    if (!$process.CloseMainWindow() -or !$process.WaitForExit(60000)) { throw 'RPCS3 GUI did not close normally.' }
    if ($process.ExitCode -ne 0) { throw "RPCS3 GUI exited with code $($process.ExitCode)." }
    Write-Output 'RPCS3 GUI reported successful firmware installation and exited with code 0.'
} catch {
    if (!$process.HasExited) {
        $windows = $desktop.FindAll([Windows.Automation.TreeScope]::Children,
            [Windows.Automation.PropertyCondition]::new($element::ProcessIdProperty, $process.Id))
        foreach ($window in $windows) {
            $window.FindAll([Windows.Automation.TreeScope]::Subtree, [Windows.Automation.Condition]::TrueCondition) |
                ForEach-Object { "$($_.Current.ControlType.ProgrammaticName) [$($_.Current.AutomationId)] $($_.Current.Name)" } |
                Add-Content (Join-Path $DiagnosticsDirectory 'gui-controls.txt')
        }
    }
    throw
} finally {
    $process.Dispose()
}
