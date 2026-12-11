using System.Runtime.Versioning;
using System.Security.Cryptography;
using System.Text.Json;
using PSNReborn.Core.Backend;

namespace PSNReborn.Desktop;

[SupportedOSPlatform("windows")]
internal sealed class WindowsAccountStore(string path)
{
    public SavedAccount? Load()
    {
        if (!File.Exists(path))
            return null;
        var plaintext = ProtectedData.Unprotect(File.ReadAllBytes(path), null, DataProtectionScope.CurrentUser);
        try { return JsonSerializer.Deserialize<SavedAccount>(plaintext); }
        finally { CryptographicOperations.ZeroMemory(plaintext); }
    }

    public void Save(SavedAccount? account)
    {
        if (account is null)
        {
            File.Delete(path);
            return;
        }

        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        var temporary = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        var plaintext = JsonSerializer.SerializeToUtf8Bytes(account);
        try
        {
            File.WriteAllBytes(temporary, ProtectedData.Protect(plaintext, null, DataProtectionScope.CurrentUser));
            File.Move(temporary, path, overwrite: true);
        }
        finally
        {
            CryptographicOperations.ZeroMemory(plaintext);
            File.Delete(temporary);
        }
    }

    internal sealed record SavedAccount(Uri ServerAddress, PsnServerSession Session);
}
