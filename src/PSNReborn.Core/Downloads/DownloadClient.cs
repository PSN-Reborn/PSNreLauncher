using System.Diagnostics;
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
        if (expectedSha256 is not null && (expectedSha256.Length != 64 || expectedSha256.Any(c => !Uri.IsHexDigit(c))))
            throw new ArgumentException("Expected SHA-256 must contain 64 hexadecimal characters.", nameof(expectedSha256));
        destination = Path.GetFullPath(destination);
        Directory.CreateDirectory(Path.GetDirectoryName(destination)!);
        var temporary = destination + "." + Guid.NewGuid().ToString("N") + ".download";
        try
        {
            using var request = new HttpRequestMessage(HttpMethod.Get, source);
            using var response = await httpClient.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, cancellationToken);
            response.EnsureSuccessStatusCode();
            if (response.StatusCode != System.Net.HttpStatusCode.OK)
                throw new InvalidDataException($"Expected a full download; received HTTP {(int)response.StatusCode}.");
            var total = response.Content.Headers.ContentLength;
            await using var input = await response.Content.ReadAsStreamAsync(cancellationToken);
            using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
            var buffer = new byte[128 * 1024];
            long received = 0;
            var timer = Stopwatch.StartNew();
            await using (var output = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write, FileShare.None, buffer.Length,
                FileOptions.Asynchronous | FileOptions.SequentialScan))
            {
                int count;
                while ((count = await input.ReadAsync(buffer, cancellationToken)) != 0)
                {
                    await output.WriteAsync(buffer.AsMemory(0, count), cancellationToken);
                    hash.AppendData(buffer, 0, count);
                    received += count;
                    progress?.Report(new DownloadProgress(received, total, received / Math.Max(timer.Elapsed.TotalSeconds, 0.001)));
                }
                await output.FlushAsync(cancellationToken);
            }
            if (total is long length && received != length)
                throw new InvalidDataException($"Download length mismatch: received {received} of {length} bytes.");
            var digest = Convert.ToHexString(hash.GetHashAndReset());
            if (expectedSha256 is not null && !CryptographicOperations.FixedTimeEquals(
                    Convert.FromHexString(digest), Convert.FromHexString(expectedSha256)))
                throw new InvalidDataException("Downloaded file checksum does not match trusted metadata.");
            cancellationToken.ThrowIfCancellationRequested();
            File.Move(temporary, destination, overwrite: false);
            return new DownloadResult(destination, received, digest);
        }
        finally
        {
            if (File.Exists(temporary)) File.Delete(temporary);
        }
    }
}
