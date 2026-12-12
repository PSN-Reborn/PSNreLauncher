using System.Text.Json;
using System.IO.Compression;
using System.Security.Cryptography;
using PSNReborn.Core.Updates;
using Xunit;

namespace PSNReborn.Core.Tests;

public sealed class Rpcs3ReleaseInstallerTests
{
    [Fact]
    public async Task DownloadsLauncherAndForkAssets()
    {
        if (Environment.GetEnvironmentVariable("PSN_VERIFY_LIVE_RELEASES") is null)
            return;

        using var http = new HttpClient(new HttpClientHandler { AllowAutoRedirect = false });
        var catalog = new ReleaseCatalog(http);
        const string previousTag = "build-ffeb16fe1ec7a6a62ac317270dab20197b060ef9";
        var rpc = await catalog.CheckRpcs3Async(previousTag);
        var launcher = await catalog.CheckLauncherAsync(new Version(0, 0));
        Assert.NotNull(rpc);
        Assert.NotNull(launcher);
        Assert.NotEqual(previousTag, rpc.Tag);
        Assert.StartsWith("https://github.com/kkerneldev/rpcs3/releases/download/", rpc.Source.AbsoluteUri);
        Assert.Equal("PSN-Reborn-Setup-x64.exe", launcher.Name);

        var directory = Path.Combine(Path.GetTempPath(), "PSN releases " + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(directory);
        try
        {
            foreach (var asset in new[] { launcher, rpc })
            {
                var destination = Path.Combine(directory, asset.Name);
                var result = await GitHubAssetDownload.DownloadAsync(http, asset, destination);
                Assert.Equal(asset.Sha256.ToUpperInvariant(), result.Sha256);
                Assert.True(result.Bytes > 0);
            }
        }
        finally
        {
            Directory.Delete(directory, recursive: true);
        }
    }

    [Fact]
    public async Task AppliesRuntimeArchive()
    {
        var archiveRoot = Environment.GetEnvironmentVariable("PSN_RPC3_ARCHIVE_ROOT");

        var parent = OperatingSystem.IsMacOS() ? AppContext.BaseDirectory : Path.GetTempPath();
        var root = Path.Combine(parent, "PSN RPCS3 更新 " + Guid.NewGuid().ToString("N"));
        var installed = Path.Combine(root, "rpcs3");
        try
        {
            Directory.CreateDirectory(installed);
            ReleaseAsset asset;
            string archive;
            if (archiveRoot is null)
            {
                var executable = new byte[] { 1, 2, 3 };
                var sha256 = Convert.ToHexString(SHA256.HashData(executable));
                await File.WriteAllBytesAsync(Path.Combine(installed, "rpcs3.exe"), executable);
                var manifest = JsonSerializer.Serialize(new { schemaVersion = 1, files = new Dictionary<string, string> { ["rpcs3.exe"] = sha256 } });
                await File.WriteAllTextAsync(Path.Combine(installed, "distribution-files.json"), manifest);
                archive = Path.Combine(root, "rpcs3_win64_test.zip");
                using (var zip = ZipFile.Open(archive, ZipArchiveMode.Create))
                {
                    await using var entry = zip.CreateEntry("rpcs3.exe").Open();
                    await entry.WriteAsync(new byte[] { 4, 5, 6 });
                }
                var digest = Convert.ToHexString(SHA256.HashData(await File.ReadAllBytesAsync(archive)));
                asset = new ReleaseAsset("test", Path.GetFileName(archive), new Uri("https://example.test/rpcs3.zip"), digest);
            }
            else
            {
                var baseline = Environment.GetEnvironmentVariable("PSN_RPC3_UPDATE_BASELINE")
                    ?? throw new InvalidOperationException("Missing staged distribution baseline.");
                using var metadata = JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(archiveRoot, "rpcs3.json")));
                var release = metadata.RootElement;
                var name = release.GetProperty("name").GetString()!;
                asset = new ReleaseAsset(release.GetProperty("tag").GetString()!, name,
                    new Uri(release.GetProperty("url").GetString()!), release.GetProperty("sha256").GetString()!);
                archive = Path.Combine(archiveRoot, name);
                foreach (var source in Directory.EnumerateFiles(baseline, "*", SearchOption.AllDirectories))
                {
                    var destination = Path.Combine(installed, Path.GetRelativePath(baseline, source));
                    Directory.CreateDirectory(Path.GetDirectoryName(destination)!);
                    File.Copy(source, destination);
                }
            }
            var save = Path.Combine("dev_hdd0", "home", "保存.txt");
            Directory.CreateDirectory(Path.GetDirectoryName(Path.Combine(installed, save))!);
            await File.WriteAllTextAsync(Path.Combine(installed, save), "user save");
            var previousExecutable = await File.ReadAllBytesAsync(Path.Combine(installed, "rpcs3.exe"));

            var backup = await new Rpcs3ReleaseInstaller().ApplyAsync(asset, archive, installed);

            Assert.Equal("user save", await File.ReadAllTextAsync(Path.Combine(installed, save)));
            Assert.Equal("user save", await File.ReadAllTextAsync(Path.Combine(backup, save)));
            Assert.Equal(previousExecutable, await File.ReadAllBytesAsync(Path.Combine(backup, "rpcs3.exe")));
            var updatedExecutable = await File.ReadAllBytesAsync(Path.Combine(installed, "rpcs3.exe"));
            Assert.False(previousExecutable.AsSpan().SequenceEqual(updatedExecutable));
            using var installedRelease = JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(installed, Rpcs3ReleaseInstaller.ReleaseMetadataName)));
            Assert.Equal(asset.Tag, installedRelease.RootElement.GetProperty("tag").GetString());
        }
        finally
        {
            if (Directory.Exists(root))
                Directory.Delete(root, recursive: true);
        }
    }
}
