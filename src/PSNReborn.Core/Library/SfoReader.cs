using System.Buffers.Binary;
using System.Text;

namespace PSNReborn.Core.Library;

public static class SfoReader
{
    private static readonly UTF8Encoding Utf8 = new(false, true);

    public static IReadOnlyDictionary<string, string> Read(ReadOnlySpan<byte> bytes)
    {
        if (bytes.Length < 20 || BinaryPrimitives.ReadUInt32LittleEndian(bytes) != 0x46535000)
            throw new InvalidDataException("Invalid PARAM.SFO header.");
        var keys = BinaryPrimitives.ReadUInt32LittleEndian(bytes[8..]);
        var values = BinaryPrimitives.ReadUInt32LittleEndian(bytes[12..]);
        var count = BinaryPrimitives.ReadUInt32LittleEndian(bytes[16..]);
        if (20UL + count * 16UL > keys || keys > values || values > bytes.Length)
            throw new InvalidDataException("Invalid PARAM.SFO tables.");

        var result = new Dictionary<string, string>(StringComparer.Ordinal);
        for (var index = 0; index < count; index++)
        {
            var entry = bytes.Slice(20 + index * 16, 16);
            var keyOffset = (ulong)keys + BinaryPrimitives.ReadUInt16LittleEndian(entry);
            var format = BinaryPrimitives.ReadUInt16LittleEndian(entry[2..]);
            var length = BinaryPrimitives.ReadUInt32LittleEndian(entry[4..]);
            var capacity = BinaryPrimitives.ReadUInt32LittleEndian(entry[8..]);
            var valueOffset = (ulong)values + BinaryPrimitives.ReadUInt32LittleEndian(entry[12..]);
            if (keyOffset >= values || length > capacity || valueOffset + capacity > (ulong)bytes.Length)
                throw new InvalidDataException("PARAM.SFO entry exceeds its table.");
            var keyBytes = bytes.Slice((int)keyOffset, (int)(values - keyOffset));
            var keyEnd = keyBytes.IndexOf((byte)0);
            if (keyEnd < 1)
                throw new InvalidDataException("PARAM.SFO key is empty or unterminated.");
            if (format != 0x0204)
                continue;
            var value = bytes.Slice((int)valueOffset, (int)length);
            var valueEnd = value.IndexOf((byte)0);
            var text = Utf8.GetString(valueEnd < 0 ? value : value[..valueEnd]);
            if (!result.TryAdd(Utf8.GetString(keyBytes[..keyEnd]), text))
                throw new InvalidDataException("PARAM.SFO contains duplicate keys.");
        }
        return result;
    }
}
