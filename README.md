# PSN Reborn

Material 3 Expressive Windows launcher for RPCS3.

## Status

2.0 C# + Avalonia migration is on `rewrite/csharp-avalonia`. Windows portable
ZIP and custom Setup.exe pass hosted build, Unicode extraction, package hash,
launcher/setup window, install, upgrade, rollback, uninstall and user-data
retention checks. Launcher account sign-in uses PSN Reborn over HTTPS. Native
sign-in from the PS3 menu still requires separate verification.

## Build

Windows distribution builds run in GitHub Actions. Open **Actions → CSharp rewrite → Run workflow** on `rewrite/csharp-avalonia`. Pull requests run analysis, tests, and launcher compilation without downloading RPCS3.

Required distribution files are obtained from `kkerneldev/rpcs3` fork release metadata during CI. PS3 firmware and games are never bundled.

## Firmware

Firmware page checks RPCS3's `dev_flash` files. Launcher can download verified
Sony firmware to a user-selected file and open RPCS3 for installation using
**File > Install Firmware**. Windows distribution builds never bundle or
download firmware.

## Structure

- `src/PSNReborn.Desktop`: C# + Avalonia launcher
- `src/PSNReborn.Core`: settings, library, RPCS3, firmware, downloads and updates
- `installer/bootstrapper`: C# installer and upgrade/uninstall engine
- `apps/launcher`: preserved Flutter reference until final parity acceptance
- `packages/shared_ui`: shared theme and components
- `scripts`: CI packaging and validation
- `.github/workflows`: quality, build, and release automation

## Limitations

Installer signing, native XMB TLS/service acceptance, backend integration and
visual screenshot parity require release-specific validation. See
`docs/BUILDING.md` and `docs/PROGRESS.md`.
