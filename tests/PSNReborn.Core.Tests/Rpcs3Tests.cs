using PSNReborn.Core.Emulation;
using Xunit;

namespace PSNReborn.Core.Tests;

public sealed class Rpcs3Tests
{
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

    [Theory]
    [InlineData(0, true)]
    [InlineData(-1073740791, false)]
    [InlineData(1, false)]
    public void NonzeroExitIsNeverSuccessful(int code, bool expected)
    {
        Assert.Equal(expected, new Rpcs3Exit(code, "out.log", "err.log").Successful);
    }
}
