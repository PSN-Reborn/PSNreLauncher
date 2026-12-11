using PSNReborn.Core.Firmware;
using Xunit;

namespace PSNReborn.Core.Tests;

public sealed class FirmwareSourceTests
{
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
