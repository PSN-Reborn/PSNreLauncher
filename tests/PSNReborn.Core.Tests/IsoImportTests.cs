using PSNReborn.Core.Library;
using Xunit;

namespace PSNReborn.Core.Tests;

public sealed class IsoImportTests
{
    [Fact]
    public async Task MissingIsoRejectedBeforeMount()
    {
        var service = new IsoImportService();
        await Assert.ThrowsAsync<ArgumentException>(() => service.ImportDiscAsync(
            Path.Combine(Path.GetTempPath(), Guid.NewGuid() + ".iso"), Path.GetTempPath()));
    }

    [Fact]
    public async Task NonIsoRejectedBeforeMount()
    {
        var path = Path.Combine(Path.GetTempPath(), "not-an-iso-" + Guid.NewGuid());
        await File.WriteAllTextAsync(path, "not an ISO");
        try
        {
            await Assert.ThrowsAsync<ArgumentException>(() => new IsoImportService().ImportDiscAsync(path, Path.GetTempPath()));
        }
        finally
        {
            File.Delete(path);
        }
    }
}
