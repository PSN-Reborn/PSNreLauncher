$ErrorActionPreference = 'Stop'
$root = Join-Path $env:RUNNER_TEMP ('manifest-test-' + [guid]::NewGuid().ToString('N'))
try {
    New-Item -ItemType Directory -Path "$root/GuiConfigs" -Force | Out-Null
    [IO.File]::WriteAllBytes("$root/rpcs3.exe", [byte[]](1, 2, 3))
    [IO.File]::WriteAllText("$root/GuiConfigs/Theme 测试.qss", 'theme')
    & "$PSScriptRoot/write_rpcs3_manifest.ps1" -PayloadDirectory $root
    $manifest = Get-Content "$root/distribution-files.json" -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($manifest.schemaVersion -ne 1) { throw 'Manifest schema missing.' }
    $properties = @($manifest.files.PSObject.Properties)
    if ($properties.Count -ne 2) { throw 'Manifest must contain exactly the supplied distribution files.' }
    foreach ($entry in $properties) {
        $actual = (Get-FileHash -LiteralPath (Join-Path $root $entry.Name) -Algorithm SHA256).Hash
        if ($actual -ne $entry.Value) { throw "Incorrect hash for $($entry.Name)" }
    }
    if (!$manifest.files.'GuiConfigs/Theme 测试.qss') { throw 'Unicode path was lost.' }
    $before = Get-Content "$root/distribution-files.json" -Raw
    New-Item -ItemType Directory -Path "$root/dev_hdd0" | Out-Null
    Set-Content "$root/dev_hdd0/save.bin" 'personal save'
    $rejected = $false
    try { & "$PSScriptRoot/write_rpcs3_manifest.ps1" -PayloadDirectory $root }
    catch {
        if ($_.Exception.Message -notlike 'User data cannot be owned*') { throw }
        $rejected = $true
    }
    if (!$rejected) { throw 'Manifest generation accepted user data.' }
    if ((Get-Content "$root/distribution-files.json" -Raw) -ne $before) { throw 'Rejected generation changed existing manifest.' }
    if ((Get-Content "$root/dev_hdd0/save.bin") -ne 'personal save') { throw 'Save data changed.' }
    'RPCS3 ownership manifest: hashes, Unicode paths and user-data rejection passed.'
} finally {
    if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
}
