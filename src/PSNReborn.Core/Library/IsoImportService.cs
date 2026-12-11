using System.Diagnostics;
using System.Text;

namespace PSNReborn.Core.Library;

public sealed class IsoImportService
{
    public async Task<string> ImportDiscAsync(string source, string library)
    {
        source = Path.GetFullPath(source);
        library = Path.GetFullPath(library);
        if (!File.Exists(source) || !source.EndsWith(".iso", StringComparison.OrdinalIgnoreCase))
            throw new ArgumentException("Choose an existing ISO file.", nameof(source));
        if (!OperatingSystem.IsWindows())
            throw new PlatformNotSupportedException("ISO import requires Windows.");
        Directory.CreateDirectory(library);
        var stage = Path.Combine(library, ".psn-disc-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(stage);
        try
        {
            var script = """
                $ErrorActionPreference = 'Stop'
                $image = $null
                try {
                  $existing = Get-DiskImage -ImagePath $env:PSN_ISO -ErrorAction SilentlyContinue
                  if ($existing -and $existing.Attached) { throw 'ISO is already mounted. Eject it before importing.' }
                  $image = Mount-DiskImage -ImagePath $env:PSN_ISO -Access ReadOnly -PassThru
                  $volumes = @($image | Get-Volume | Where-Object DriveLetter)
                  if ($volumes.Count -ne 1) { throw 'ISO must contain one readable volume.' }
                  $game = Join-Path ($volumes[0].DriveLetter + ':\') 'PS3_GAME'
                  if (!(Test-Path (Join-Path $game 'PARAM.SFO')) -or !(Test-Path (Join-Path $game 'USRDIR/EBOOT.BIN'))) {
                    throw 'ISO has no readable PS3 game. Encrypted images must be decrypted before importing.'
                  }
                  Copy-Item -LiteralPath $game -Destination $env:PSN_STAGE -Recurse
                } finally {
                  if ($image) { Dismount-DiskImage -ImagePath $env:PSN_ISO | Out-Null }
                }
                """;
            var encoded = Convert.ToBase64String(Encoding.Unicode.GetBytes(script));
            var powershell = Path.Combine(Environment.SystemDirectory, "WindowsPowerShell", "v1.0", "powershell.exe");
            var info = new ProcessStartInfo(powershell) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardError = true };
            info.ArgumentList.Add("-NoProfile");
            info.ArgumentList.Add("-NonInteractive");
            info.ArgumentList.Add("-EncodedCommand");
            info.ArgumentList.Add(encoded);
            info.Environment["PSN_ISO"] = source;
            info.Environment["PSN_STAGE"] = stage;
            using var process = Process.Start(info) ?? throw new IOException("Could not start PowerShell ISO importer.");
            var error = await process.StandardError.ReadToEndAsync();
            await process.WaitForExitAsync();
            if (process.ExitCode != 0)
                throw new IOException($"ISO import failed (exit {process.ExitCode}): {error.Trim()}");
            var scan = await GameLibrary.ScanAsync([Path.Combine(stage, "PS3_GAME")]);
            if (scan.Games.Count != 1 || scan.Issues.Count != 0)
                throw new InvalidDataException("ISO does not contain one readable PS3 game with valid metadata.");
            var destination = Path.Combine(library, "disc-" + Guid.NewGuid().ToString("N"));
            Directory.Move(stage, destination);
            return destination;
        }
        catch
        {
            if (Directory.Exists(stage))
                Directory.Delete(stage, recursive: true);
            throw;
        }
    }
}
