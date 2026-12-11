using System.Diagnostics;
using System.Net;
using System.Net.Http.Headers;
using System.Security.Cryptography;

namespace PSNReborn.Core.Downloads;

public sealed record DownloadProgress(long Received, long? Total, double BytesPerSecond)
{
    public double? Fraction => Total is > 0 ? (double)Received / Total.Value : null;
}

public sealed record DownloadResult(string Destination, long Bytes, string Sha256);

public sealed class DownloadClient(HttpClient httpClient)
{
    public async Task<DownloadResult> DownloadAsync(Uri source, string destination, string? expectedSha256 = null,
        IProgress<DownloadProgress>? progress = null, CancellationToken cancellationToken = default)
    {
        if (!source.IsAbsoluteUri || source.Scheme is not ("http" or "https"))
            throw new ArgumentException("Downloads require an absolute HTTP(S) URL.", nameof(source));
        destination = Path.GetFullPath(destination);
        Directory.CreateDirectory(Path.GetDirectoryName(destination)!);
        var temporary = destination + "." + Guid.NewGuid().ToString("N") + ".download";
        try
        {
            using var request = new HttpRequestMessage(HttpMethod.Get, source);
            using var response = await httpClient.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, cancellationToken);
            response.EnsureSuccessStatusCode();
            var total = response.Content.Headers.ContentLength;
            await using var input = await response.Content.ReadAsStreamAsync(cancellationToken);
            await using var output = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write, FileShare.None, 128 * 1024,
                FileOptions.Asynchronous | FileOptions.SequentialScan | FileOptions.WriteThrough);
            using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
            var buffer = new byte[128 * 1024];
            long received = 0;
            var timer = Stopwatch.StartNew();
            while (true)
            {
                var count = await input.ReadAsync(buffer, cancellationToken);
                if (count == 0) break;
                await output.WriteAsync(buffer.AsMemory(0, count), cancellationToken);
                hash.AppendData(buffer, 0, count);
                received += count;
                progress?.Report(new DownloadProgress(received, total, received / Math.Max(timer.Elapsed.TotalSeconds, 0.001)));
            }
            await output.FlushAsync(cancellationToken);
            var digest = Convert.ToHexString(hash.GetHashAndReset());
            if (expectedSha256 is not null && !CryptographicOperations.FixedTimeEquals(
                    Convert.FromHexString(digest), Convert.FromHexString(expectedSha256)))
                throw new InvalidDataException("Downloaded file checksum does not match trusted metadata.");
            File.Move(temporary, destination, overwrite: true);
            return new DownloadResult(destination, received, digest);
        }
        finally
        {
            if (File.Exists(temporary)) File.Delete(temporary);
        }
    }
}
