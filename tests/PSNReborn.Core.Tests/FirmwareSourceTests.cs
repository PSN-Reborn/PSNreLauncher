using PSNReborn.Core.Firmware;
using Xunit;

namespace PSNReborn.Core.Tests;

public sealed class FirmwareSourceTests
{
    [Fact]
    public async Task RecognizesInstalledFirmware()
    {
        var directory = Environment.GetEnvironmentVariable("PSN_VERIFY_INSTALLED_FIRMWARE");
        if (directory is null)
            return;

        var state = await FirmwareFiles.InspectAsync(directory);
        Assert.True(state.FilesPresent);
        Assert.Equal("04.9300", state.Version);
    }

    [Fact]
    public async Task DownloadsPinnedSonyFirmwareWhenRequested()
    {
        var directory = Environment.GetEnvironmentVariable("PSN_VERIFY_FIRMWARE_DIRECTORY");
        if (directory is null)
            return;

        using var http = new HttpClient(new HttpClientHandler { AllowAutoRedirect = false });
        using var timeout = new CancellationTokenSource(TimeSpan.FromMinutes(5));
        var destination = Path.Combine(directory, "PS3UPDAT.PUP");
        try
        {
            var result = await new FirmwareSource(http).DownloadAsync(destination, new Progress<PSNReborn.Core.Downloads.DownloadProgress>(), timeout.Token);
            Assert.Equal(destination, result.Destination);
            Assert.True(result.Bytes > 0);
        }
        finally
        {
            File.Delete(destination);
        }
    }

    [Fact]
    public void AcceptsOnlySonyCdnPupLink()
    {
        var uri = FirmwareSource.ParseDownloadLink("<a href=\"http://dus01.ps3.update.playstation.net/update/ps3/image/us/2026/PS3UPDAT.PUP\">download</a>");
        Assert.True(FirmwareSource.IsOfficialFirmwareUri(uri));
    }

    [Theory]
    [InlineData("https://dus01.ps3.update.playstation.net/update/ps3/image/us/2026/PS3UPDAT.PUP?x=1")]
    [InlineData("http://example.test/update/ps3/image/us/2026/PS3UPDAT.PUP")]
    [InlineData("http://dus01.ps3.update.playstation.net:80/update/ps3/image/us/2026/PS3UPDAT.PUP")]
    public void RejectsAmbiguousOrUnsafeUri(string value) => Assert.False(FirmwareSource.IsOfficialFirmwareUri(new Uri(value)));

    [Fact]
    public void AmbiguousPageFailsClosed()
    {
        var html = "<a href=\"http://dus01.ps3.update.playstation.net/update/ps3/image/us/a/PS3UPDAT.PUP\"></a>" +
                   "<a href=\"http://dus02.ps3.update.playstation.net/update/ps3/image/us/b/PS3UPDAT.PUP\"></a>";
        Assert.Throws<FormatException>(() => FirmwareSource.ParseDownloadLink(html));
    }
}
