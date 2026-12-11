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
