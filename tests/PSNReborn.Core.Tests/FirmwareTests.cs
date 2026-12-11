using PSNReborn.Core.Firmware;
using Xunit;

namespace PSNReborn.Core.Tests;

public sealed class FirmwareTests : IDisposable
{
    private readonly string root = Path.Combine(Path.GetTempPath(), "PSN firmware 测试 " + Guid.NewGuid());

    [Theory]
    [InlineData(-1073740791, true, 0, false)]
    [InlineData(0, true, -1073740791, false)]
    [InlineData(0, false, 0, false)]
    [InlineData(0, true, 0, true)]
    public void CleanExitAndRecognitionAreBothRequired(int install, bool recognized, int restart, bool successful)
    {
        var result = new FirmwareOutcome(new FirmwareState(true, "04.9300"), install, recognized, restart);
        Assert.Equal(successful, result.Successful);
        if (install != 0)
            Assert.Contains("0xC0000409", result.Description);
    }

    [Fact]
    public async Task FilePresenceDoesNotCountAsProcessRecognition()
    {
        var version = Path.Combine(root, "dev_flash", "vsh", "etc", "version.txt");
        var module = Path.Combine(root, "dev_flash", "sys", "external", "liblv2.sprx");
        Directory.CreateDirectory(Path.GetDirectoryName(version)!);
        Directory.CreateDirectory(Path.GetDirectoryName(module)!);
        await File.WriteAllTextAsync(version, "release:04.9300:\n");
        await File.WriteAllBytesAsync(module, [1]);
        var files = await FirmwareFiles.InspectAsync(root);
        Assert.True(files.FilesPresent);
        Assert.False(new FirmwareOutcome(files, 0, false, null).Successful);
        await File.WriteAllBytesAsync(module, []);
        Assert.False((await FirmwareFiles.InspectAsync(root)).FilesPresent);
    }

    [Fact]
    public async Task InvalidPupRejectedWithoutChangingSource()
    {
        Directory.CreateDirectory(root);
        var path = Path.Combine(root, "PS3UPDAT.PUP");
        var bytes = new byte[48];
        await File.WriteAllBytesAsync(path, bytes);
        await Assert.ThrowsAsync<InvalidDataException>(() => FirmwareFiles.ValidatePupAsync(path));
        Assert.Equal(bytes, await File.ReadAllBytesAsync(path));
    }

    public void Dispose()
    {
        if (Directory.Exists(root))
            Directory.Delete(root, recursive: true);
    }
}
