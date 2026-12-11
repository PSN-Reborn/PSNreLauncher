using System.Diagnostics;
using PSNReborn.Core.Emulation;
using Xunit;

namespace PSNReborn.Core.Tests;

public sealed class Rpcs3Tests : IDisposable
{
    private readonly string root = Path.Combine(Path.GetTempPath(), "PSN RPCS3 テスト " + Guid.NewGuid());

    [Fact]
    public void PortableWindowsLayoutPreservesUnicodeRoot()
    {
        var root = Path.Combine(Path.GetTempPath(), "PSN Reborn 测试");
        var installation = Rpcs3Installation.WindowsBundle(root);
        Assert.Equal(Path.Combine(root, "rpcs3", "rpcs3.exe"), installation.ExecutablePath);
        Assert.Equal(Path.Combine(root, "rpcs3"), installation.WorkingDirectory);
        Assert.Equal(installation.WorkingDirectory, installation.DataDirectory);
    }

    [Fact]
    public void MissingEmulatorIsNotAvailable()
    {
        var installation = Rpcs3Installation.WindowsBundle(Path.Combine(Path.GetTempPath(), Guid.NewGuid().ToString()));
        Assert.Throws<FileNotFoundException>(installation.Validate);
    }

    [Fact]
    public async Task UpdateExcludesProcessesStartedOutsideLauncher()
    {
        // The test host is a real running process that the RPCS3 service did not start.
        using var external = Process.GetCurrentProcess();
        var executable = Path.Combine(root, external.ProcessName + (OperatingSystem.IsWindows() ? ".exe" : ""));
        var service = new Rpcs3Process(new Rpcs3Installation(executable, root, root), root);
        var ran = false;
        await Assert.ThrowsAsync<InvalidOperationException>(() => service.WhileStoppedAsync(() =>
        {
            ran = true;
            return Task.CompletedTask;
        }));
        Assert.False(ran);
    }

    [Fact]
    public async Task InvalidPackageIsRejectedBeforeProcessLaunch()
    {
        Directory.CreateDirectory(root);
        var package = Path.Combine(root, "bad.pkg");
        await File.WriteAllBytesAsync(package, [1, 2, 3, 4]);
        var process = new Rpcs3Process(Rpcs3Installation.WindowsBundle(root), Path.Combine(root, "logs"));
        await Assert.ThrowsAsync<InvalidDataException>(() => process.InstallPackageAsync(package));
    }

    [Fact]
    public async Task InvalidLicenseIsRejectedBeforeCopy()
    {
        Directory.CreateDirectory(root);
        var license = Path.Combine(root, "bad.rap");
        await File.WriteAllBytesAsync(license, [1]);
        var process = new Rpcs3Process(Rpcs3Installation.WindowsBundle(root), Path.Combine(root, "logs"));
        await Assert.ThrowsAsync<InvalidDataException>(() => process.ImportLicenseAsync(license));
    }

    [Fact]
    public async Task RealChildUsesWorkingDirectoryAndPreservesBothStreamsAndExitCode()
    {
        Directory.CreateDirectory(root);
        var executable = OperatingSystem.IsWindows() ? Path.Combine(Environment.SystemDirectory, "cmd.exe") : "/bin/sh";
        string[] arguments = OperatingSystem.IsWindows()
            ? ["/d", "/c", "echo rpc-output>working.txt & echo rpc-error>&2 & exit /b 42"]
            : ["-c", "echo rpc-output >working.txt; echo rpc-error >&2; exit 42"];
        var process = new Rpcs3Process(new Rpcs3Installation(executable, root, root), Path.Combine(root, "logs"));
        // File creation checks the real working directory without depending on console encoding.
        var result = await process.RunAsync(arguments);
        Assert.Equal(42, result.Code);
        Assert.Equal("rpc-output", (await File.ReadAllTextAsync(Path.Combine(root, "working.txt"))).Trim());
        Assert.Contains("rpc-error", await File.ReadAllTextAsync(result.StandardErrorPath));
        Assert.True(File.Exists(result.StandardOutputPath));
    }

    [Theory]
    [InlineData(0, true)]
    [InlineData(-1073740791, false)]
    [InlineData(1, false)]
    public void NonzeroExitIsNeverSuccessful(int code, bool expected)
    {
        Assert.Equal(expected, new Rpcs3Exit(code, "out.log", "err.log").Successful);
    }

    public void Dispose()
    {
        if (Directory.Exists(root))
            Directory.Delete(root, recursive: true);
    }
}
