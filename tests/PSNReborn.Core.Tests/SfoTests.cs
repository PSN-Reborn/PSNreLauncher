using System.Buffers.Binary;
using System.Text;
using PSNReborn.Core.Library;
using Xunit;

namespace PSNReborn.Core.Tests;

public sealed class SfoTests
{
    [Fact]
    public void ReadsUtf8Title()
    {
        var bytes = CreateTitle("Test 测试");
        Assert.Equal("Test 测试", SfoReader.Read(bytes)["TITLE"]);
    }

    [Fact]
    public void RejectsOverflowingValueOffset()
    {
        var bytes = CreateTitle("Test");
        BinaryPrimitives.WriteUInt32LittleEndian(bytes.AsSpan(32), uint.MaxValue);
        Assert.Throws<InvalidDataException>(() => SfoReader.Read(bytes));
    }

    [Fact]
    public void RejectsUnterminatedKey()
    {
        var bytes = CreateTitle("Test");
        bytes[41] = (byte)'X';
        Assert.Throws<InvalidDataException>(() => SfoReader.Read(bytes));
    }

    [Fact]
    public async Task MissingRootIsReportedWithoutInventingGames()
    {
        var result = await GameLibrary.ScanAsync([Path.Combine(Path.GetTempPath(), Guid.NewGuid().ToString())]);
        Assert.Empty(result.Games);
        Assert.Single(result.Issues);
    }

    private static byte[] CreateTitle(string title)
    {
        var text = Encoding.UTF8.GetBytes(title + "\0");
        var bytes = new byte[42 + text.Length];
        BinaryPrimitives.WriteUInt32LittleEndian(bytes, 0x46535000);
        BinaryPrimitives.WriteUInt32LittleEndian(bytes.AsSpan(8), 36);
        BinaryPrimitives.WriteUInt32LittleEndian(bytes.AsSpan(12), 42);
        BinaryPrimitives.WriteUInt32LittleEndian(bytes.AsSpan(16), 1);
        BinaryPrimitives.WriteUInt16LittleEndian(bytes.AsSpan(22), 0x0204);
        BinaryPrimitives.WriteUInt32LittleEndian(bytes.AsSpan(24), (uint)text.Length);
        BinaryPrimitives.WriteUInt32LittleEndian(bytes.AsSpan(28), (uint)text.Length);
        Encoding.ASCII.GetBytes("TITLE\0").CopyTo(bytes, 36);
        text.CopyTo(bytes, 42);
        return bytes;
    }
}
