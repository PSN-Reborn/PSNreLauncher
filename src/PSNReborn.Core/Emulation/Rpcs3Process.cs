using System.Diagnostics;

namespace PSNReborn.Core.Emulation;

public sealed record Rpcs3Exit(int Code, string StandardOutputPath, string StandardErrorPath)
{
    public bool Successful => Code == 0;
}

/// <summary>Owns one launched process until exit; never terminates RPCS3 to manufacture completion.</summary>
public sealed class Rpcs3Process(Rpcs3Installation installation, string diagnosticsDirectory)
{
    private readonly SemaphoreSlim processGate = new(1, 1);

    public async Task WhileStoppedAsync(Func<Task> action)
    {
        if (!await processGate.WaitAsync(0))
            throw new InvalidOperationException("Close RPCS3 before applying an update.");
        try
        {
            var processes = Process.GetProcessesByName(Path.GetFileNameWithoutExtension(installation.ExecutablePath));
            try
            {
                // Any live RPCS3 instance may be using this installation's data directory.
                if (processes.Any(process => !process.HasExited))
                    throw new InvalidOperationException("Close all RPCS3 instances before applying an update.");
            }
            finally
            {
                foreach (var process in processes)
                    process.Dispose();
            }
            await action();
        }
        finally
        {
            processGate.Release();
        }
    }

    public Task<Rpcs3Exit> LaunchGameAsync(string directory, CancellationToken cancellationToken = default) =>
        RunAsync([FindGameExecutable(directory)], cancellationToken);

    public Task<Rpcs3Exit> LaunchXmbAsync(CancellationToken cancellationToken = default)
    {
        var vsh = Path.Combine(installation.DataDirectory, "dev_flash", "vsh", "module", "vsh.self");
        if (!File.Exists(vsh))
            throw new FileNotFoundException("Install PS3 firmware before opening the PS3 menu.", vsh);
        return RunAsync(["--no-gui", vsh], cancellationToken);
    }

    public async Task<Rpcs3Exit> InstallPackageAsync(string path, CancellationToken cancellationToken = default)
    {
        path = Path.GetFullPath(path);
        await using var source = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 4096, true);
        var magic = new byte[4];
        if (source.Length < magic.Length)
            throw new InvalidDataException("Truncated PS3 PKG package.");
        await source.ReadExactlyAsync(magic, cancellationToken);
        if (!magic.AsSpan().SequenceEqual("\u007fPKG"u8))
            throw new InvalidDataException("Not a PS3 PKG package.");
        return await RunAsync(["--installpkg", path], cancellationToken);
    }

    public async Task<string> ImportLicenseAsync(string path, CancellationToken cancellationToken = default)
    {
        var name = Path.GetFileNameWithoutExtension(path);
        if (!string.Equals(Path.GetExtension(path), ".rap", StringComparison.OrdinalIgnoreCase) ||
            name.Length == 0 || name.Any(character => !char.IsAsciiLetterOrDigit(character) && character is not ('_' or '-')))
            throw new InvalidDataException("Choose a RAP file with a valid license filename.");
        await using var source = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 4096, true);
        if (source.Length != 16)
            throw new InvalidDataException("RAP licenses must contain exactly 16 bytes.");
        var license = new byte[16];
        await source.ReadExactlyAsync(license, cancellationToken);

        if (!await processGate.WaitAsync(0, cancellationToken))
            throw new InvalidOperationException("Close RPCS3 before importing a license.");
        try
        {
            installation.Validate();
            var directory = Path.Combine(installation.DataDirectory, "dev_hdd0", "home", "00000001", "exdata");
            Directory.CreateDirectory(directory);
            var destination = Path.Combine(directory, name + ".rap");
            var temporary = Path.Combine(directory, Guid.NewGuid().ToString("N") + ".tmp");
            try
            {
                await File.WriteAllBytesAsync(temporary, license, cancellationToken);
                File.Move(temporary, destination, overwrite: false);
                return destination;
            }
            finally
            {
                File.Delete(temporary);
            }
        }
        finally
        {
            processGate.Release();
        }
    }

    private static string FindGameExecutable(string directory)
    {
        var executable = Path.GetFullPath(Path.Combine(directory, "USRDIR", "EBOOT.BIN"));
        if (!File.Exists(executable))
            throw new FileNotFoundException("Game executable is missing. Refresh your library to update it.", executable);
        return executable;
    }

    public async Task<Rpcs3Exit> RunAsync(IEnumerable<string> arguments, CancellationToken cancellationToken = default)
    {
        if (!await processGate.WaitAsync(0, cancellationToken))
            throw new InvalidOperationException("RPCS3 is already running through this launcher.");
        try
        {
            installation.Validate();
            cancellationToken.ThrowIfCancellationRequested();
            Directory.CreateDirectory(diagnosticsDirectory);
            var id = Guid.NewGuid().ToString("N");
            var stdout = Path.Combine(diagnosticsDirectory, id + "-stdout.log");
            var stderr = Path.Combine(diagnosticsDirectory, id + "-stderr.log");
            var start = new ProcessStartInfo(installation.ExecutablePath)
            {
                WorkingDirectory = installation.WorkingDirectory,
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true
            };
            foreach (var argument in arguments)
                start.ArgumentList.Add(argument);
            await using var output = new FileStream(stdout, FileMode.CreateNew, FileAccess.Write, FileShare.Read, 8192, true);
            await using var error = new FileStream(stderr, FileMode.CreateNew, FileAccess.Write, FileShare.Read, 8192, true);
            using var process = Process.Start(start) ?? throw new IOException("RPCS3 process could not be started.");
            // After launch, cancellation must not release exclusivity while RPCS3 is alive.
            // User closes RPCS3 normally; diagnostics streams are always drained concurrently.
            await Task.WhenAll(process.StandardOutput.BaseStream.CopyToAsync(output),
                process.StandardError.BaseStream.CopyToAsync(error), process.WaitForExitAsync());
            return new Rpcs3Exit(process.ExitCode, stdout, stderr);
        }
        finally
        {
            processGate.Release();
        }
    }
}
