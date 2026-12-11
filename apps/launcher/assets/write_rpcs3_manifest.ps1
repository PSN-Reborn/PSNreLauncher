param([Parameter(Mandatory = $true)][string]$PayloadDirectory)
$ErrorActionPreference = 'Stop'
$root = (Get-Item -LiteralPath $PayloadDirectory).FullName.TrimEnd('\', '/')
$manifestName = 'distribution-files.json'
$files = @{}
foreach ($item in Get-ChildItem -LiteralPath $root -Recurse -Force) {
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "RPCS3 distribution contains a reparse point: $($item.FullName)"
    }
    if ($item.PSIsContainer) { continue }
    $relative = $item.FullName.Substring($root.Length + 1).Replace('\', '/')
    if ($relative -eq $manifestName) { continue }
    if ($relative -match '^(dev_hdd[01]|dev_flash[23]?|savedata|cache|log|captures|screenshots|savestates)(/|$)' -or
        $relative -match '^(config|vfs|rpcn)\.yml$') {
        throw "User data cannot be owned by the RPCS3 distribution: $relative"
    }
    $files[$relative] = (Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
}
if (!$files.ContainsKey('rpcs3.exe')) { throw 'RPCS3 distribution executable missing.' }
$manifest = @{ schemaVersion = 1; files = $files }
$json = $manifest | ConvertTo-Json -Depth 4
[IO.File]::WriteAllText((Join-Path $root $manifestName), $json, [Text.UTF8Encoding]::new($false))
