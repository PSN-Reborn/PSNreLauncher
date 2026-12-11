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
    public Task<DownloadResult> DownloadAsync(Uri source, string destination, string? expectedSha256 = null,
        IProgress<DownloadProgress>? progress = null, CancellationToken cancellationToken = default) =>
        TransferAsync(source, destination, expectedSha256, null, progress, cancellationToken);

    internal Task<DownloadResult> ResumeAsync(Uri source, string destination, Guid transferId,
        IProgress<DownloadProgress> progress, CancellationToken cancellationToken) =>
        TransferAsync(source, destination, null, transferId, progress, cancellationToken);

    private async Task<DownloadResult> TransferAsync(Uri source, string destination, string? expectedSha256,
        Guid? transferId, IProgress<DownloadProgress>? progress, CancellationToken cancellationToken)
    {
        if (!source.IsAbsoluteUri || source.Scheme is not ("http" or "https"))
            throw new ArgumentException("Downloads require an absolute HTTP(S) URL.", nameof(source));
        if (expectedSha256 is not null && (expectedSha256.Length != 64 || expectedSha256.Any(c => !Uri.IsHexDigit(c))))
            throw new ArgumentException("Expected SHA-256 must contain 64 hexadecimal characters.", nameof(expectedSha256));
        destination = Path.GetFullPath(destination);
        if (File.Exists(destination))
            throw new IOException("Download destination already exists.");
        Directory.CreateDirectory(Path.GetDirectoryName(destination)!);
        var temporary = destination + "." + (transferId ?? Guid.NewGuid()).ToString("N") + ".download";
        var validatorPath = temporary + ".etag";
        var buffer = new byte[128 * 1024];
        var ownsTemporary = false;
        try
        {
            long received;
            string digest;
            await using (var output = new FileStream(temporary, transferId is null ? FileMode.CreateNew : FileMode.OpenOrCreate,
                FileAccess.ReadWrite, FileShare.None, buffer.Length,
                FileOptions.Asynchronous | FileOptions.SequentialScan))
            {
                ownsTemporary = true;
                var validator = output.Length > 0 && transferId is not null && File.Exists(validatorPath)
                    ? await File.ReadAllTextAsync(validatorPath, cancellationToken) : null;
                var offset = EntityTagHeaderValue.TryParse(validator, out var tag) && IsStrong(tag) ? output.Length : 0;
                using var response = await RequestDownloadAsync(source, offset, tag, cancellationToken);
                response.EnsureSuccessStatusCode();
                var total = response.Content.Headers.ContentLength;
                if (response.StatusCode == HttpStatusCode.OK)
                {
                    if (transferId is not null && response.Content.Headers.ContentEncoding.Any(value =>
                            !value.Equals("identity", StringComparison.OrdinalIgnoreCase)))
                        throw new InvalidDataException("Download server returned encoded content despite requesting identity encoding.");
                    // Invalidate old metadata before changing bytes or writing a new validator.
                    if (transferId is not null)
                        File.Delete(validatorPath);
                    offset = 0;
                    output.SetLength(0);
                    if (transferId is not null && IsStrong(response.Headers.ETag))
                        await File.WriteAllTextAsync(validatorPath, response.Headers.ETag!.ToString(), cancellationToken);
                }
                else
                {
                    total = ValidatePartialResponse(response, offset, tag);
                }

                output.Position = offset;
                received = offset;
                var timer = Stopwatch.StartNew();
                await using var input = await response.Content.ReadAsStreamAsync(cancellationToken);
                int count;
                while ((count = await input.ReadAsync(buffer, cancellationToken)) != 0)
                {
                    if (total is long expectedLength && count > expectedLength - received)
                        throw new InvalidDataException("Download body exceeds declared length.");
                    await output.WriteAsync(buffer.AsMemory(0, count), cancellationToken);
                    received += count;
                    progress?.Report(new DownloadProgress(received, total, (received - offset) / Math.Max(timer.Elapsed.TotalSeconds, 0.001)));
                }
                await output.FlushAsync(cancellationToken);
                if (total is long length && received != length)
                    throw new InvalidDataException($"Download length mismatch: received {received} of {length} bytes.");
                output.Position = 0;
                digest = Convert.ToHexString(await SHA256.HashDataAsync(output, cancellationToken));
            }
            if (expectedSha256 is not null && !CryptographicOperations.FixedTimeEquals(
                    Convert.FromHexString(digest), Convert.FromHexString(expectedSha256)))
                throw new InvalidDataException("Downloaded file checksum does not match trusted metadata.");
            cancellationToken.ThrowIfCancellationRequested();
            if (transferId is not null)
                File.Delete(validatorPath);
            File.Move(temporary, destination, overwrite: false);
            ownsTemporary = false;
            return new DownloadResult(destination, received, digest);
        }
        finally
        {
            if (transferId is null && ownsTemporary)
                File.Delete(temporary);
        }
    }

    private async Task<HttpResponseMessage> RequestDownloadAsync(Uri source, long offset, EntityTagHeaderValue? tag,
        CancellationToken cancellationToken)
    {
        using var request = new HttpRequestMessage(HttpMethod.Get, source);
        request.Headers.AcceptEncoding.ParseAdd("identity");
        if (offset > 0)
        {
            request.Headers.Range = new RangeHeaderValue(offset, null);
            request.Headers.IfRange = new RangeConditionHeaderValue(tag!);
        }
        var response = await httpClient.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, cancellationToken);
        if (offset > 0 && response.StatusCode == HttpStatusCode.RequestedRangeNotSatisfiable)
        {
            response.Dispose();
            var full = await RequestDownloadAsync(source, 0, null, cancellationToken);
            if (full.StatusCode == HttpStatusCode.PartialContent)
            {
                full.Dispose();
                throw new InvalidDataException("Download server returned a range without a range request.");
            }
            return full;
        }
        return response;
    }

    private static long ValidatePartialResponse(HttpResponseMessage response, long offset, EntityTagHeaderValue? tag)
    {
        var range = response.Content.Headers.ContentRange;
        if (offset <= 0 || response.StatusCode != HttpStatusCode.PartialContent || tag is null || !tag.Equals(response.Headers.ETag) ||
            response.Content.Headers.ContentEncoding.Any(value => !value.Equals("identity", StringComparison.OrdinalIgnoreCase)) ||
            range is not { Unit: "bytes", From: long from, To: long to, Length: long length } || from != offset ||
            length <= offset || to != length - 1 || response.Content.Headers.ContentLength is long count && count != length - offset)
            throw new InvalidDataException("Download server returned an invalid range response.");
        return length;
    }

    private static bool IsStrong(EntityTagHeaderValue? tag) => tag is { IsWeak: false, Tag: not "*" };
}
