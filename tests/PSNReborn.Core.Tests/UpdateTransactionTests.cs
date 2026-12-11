using System.Security.Cryptography;
using System.Text.Json;
using PSNReborn.Core.Updates;
using Xunit;

namespace PSNReborn.Core.Tests;

public sealed class UpdateTransactionTests : IDisposable
{
    // macOS exposes its standard temporary directory under the /var symlink.
    private static string TempDirectory => OperatingSystem.IsMacOS() && Path.GetTempPath().StartsWith("/var/", StringComparison.Ordinal)
        ? "/private" + Path.GetTempPath()
        : Path.GetTempPath();
    private readonly string root = Path.Combine(TempDirectory, "PSN updater 测试 " + Guid.NewGuid());

    [Fact]
    public async Task SwapsOwnedPayloadAndPreservesUserData()
    {
        var installed = Path.Combine(root, "installed");
        var stage = Path.Combine(root, "stage");
        await CreatePayloadAsync(installed, "old");
        Directory.CreateDirectory(Path.Combine(installed, "dev_hdd0", "empty"));
        await File.WriteAllTextAsync(Path.Combine(installed, "dev_hdd0", "settings.yml"), "user");
        await CreatePayloadAsync(stage, "new");
        var backup = await new Rpcs3UpdateTransaction().ApplyAsync(installed, stage);
        Assert.Equal("new", await File.ReadAllTextAsync(Path.Combine(installed, "rpcs3.exe")));
        Assert.Equal("user", await File.ReadAllTextAsync(Path.Combine(installed, "dev_hdd0", "settings.yml")));
        Assert.True(Directory.Exists(Path.Combine(installed, "dev_hdd0", "empty")));
        Assert.Equal("old", await File.ReadAllTextAsync(Path.Combine(backup, "rpcs3.exe")));
    }

    [Fact]
    public async Task PostSwapCorruptionRestoresOriginal()
    {
        var installed = Path.Combine(root, "installed");
        var stage = Path.Combine(root, "stage");
        await CreatePayloadAsync(installed, "old");
        await CreatePayloadAsync(stage, "new");
        await File.WriteAllTextAsync(Path.Combine(installed, "config.yml"), "original settings");
        var updater = new Rpcs3UpdateTransaction(path => File.WriteAllText(Path.Combine(path, "config.yml"), "corrupt"));

        await Assert.ThrowsAsync<InvalidDataException>(() => updater.ApplyAsync(installed, stage));

        Assert.Equal("old", await File.ReadAllTextAsync(Path.Combine(installed, "rpcs3.exe")));
        Assert.Equal("original settings", await File.ReadAllTextAsync(Path.Combine(installed, "config.yml")));
    }

    [Fact]
    public async Task ModifiedOwnedFileRefusesUpdateWithoutChangingInstall()
    {
        var installed = Path.Combine(root, "installed");
        var stage = Path.Combine(root, "stage");
        await CreatePayloadAsync(installed, "old");
        await File.AppendAllTextAsync(Path.Combine(installed, "rpcs3.exe"), "modified");
        await CreatePayloadAsync(stage, "new");
        await Assert.ThrowsAsync<InvalidDataException>(() => new Rpcs3UpdateTransaction().ApplyAsync(installed, stage));
        Assert.Contains("modified", await File.ReadAllTextAsync(Path.Combine(installed, "rpcs3.exe")));
    }

    [Fact]
    public async Task TraversalManifestRefusesUpdate()
    {
        var installed = Path.Combine(root, "installed");
        var stage = Path.Combine(root, "stage");
        await CreatePayloadAsync(installed, "old");
        await CreatePayloadAsync(stage, "new");
        var manifest = new { schemaVersion = 1, files = new Dictionary<string, string> { ["../escape"] = new string('0', 64), ["rpcs3.exe"] = Hash(Path.Combine(stage, "rpcs3.exe")) } };
        await File.WriteAllTextAsync(Path.Combine(stage, "distribution-files.json"), JsonSerializer.Serialize(manifest));
        await Assert.ThrowsAsync<InvalidDataException>(() => new Rpcs3UpdateTransaction().ApplyAsync(installed, stage));
    }

    private static async Task CreatePayloadAsync(string directory, string executable)
    {
        Directory.CreateDirectory(directory);
        await File.WriteAllTextAsync(Path.Combine(directory, "rpcs3.exe"), executable);
        var manifest = new { schemaVersion = 1, files = new Dictionary<string, string> { ["rpcs3.exe"] = Hash(Path.Combine(directory, "rpcs3.exe")) } };
        await File.WriteAllTextAsync(Path.Combine(directory, "distribution-files.json"), JsonSerializer.Serialize(manifest));
    }

    private static string Hash(string path) => Convert.ToHexString(SHA256.HashData(File.ReadAllBytes(path)));
    public void Dispose()
    {
        if (Directory.Exists(root))
            Directory.Delete(root, recursive: true);
    }
}
