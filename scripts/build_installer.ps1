param([string]$PackageDirectory = 'dist', [switch]$AvaloniaInstaller)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path $PackageDirectory).Path
$payload = Join-Path $env:RUNNER_TEMP 'psn-setup-resources'
New-Item -ItemType Directory -Force $payload | Out-Null
$buildProperties = @("-p:PayloadDirectory=$payload")
if ($AvaloniaInstaller) {
    $buildProperties += '-p:AvaloniaInstaller=true'
} else {
    Compress-Archive -Path 'apps/installer/build/windows/x64/runner/Release/*' -DestinationPath "$payload/installer-ui.zip" -CompressionLevel Fastest -Force
}
Compress-Archive -Path "$root/PSN-Reborn/*" -DestinationPath "$payload/payload.zip" -CompressionLevel Fastest -Force
dotnet publish installer/bootstrapper/Bootstrapper.csproj -c Release -o "$env:RUNNER_TEMP/psn-bootstrapper" @buildProperties
if ($LASTEXITCODE -ne 0) { throw 'Native bootstrapper build failed.' }
Copy-Item "$env:RUNNER_TEMP/psn-bootstrapper/PSN-Reborn-Setup-x64.exe" $root
$checksums = Get-ChildItem $root -File | Where-Object { $_.Extension -in '.exe', '.zip' } | Get-FileHash -Algorithm SHA256 | ForEach-Object { "$($_.Hash)  $(Split-Path $_.Path -Leaf)" }
Set-Content "$root/SHA256SUMS.txt" $checksums
