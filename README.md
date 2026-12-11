# PSN Reborn

Material 3 Expressive Windows launcher for RPCS3.

## Status

2.0 C# + Avalonia migration is on `rewrite/csharp-avalonia`. Windows portable
ZIP and custom Setup.exe pass hosted build, Unicode extraction, package hash,
launcher/setup window, install, upgrade, rollback, uninstall and user-data
retention checks. PSN backend is not implemented and launcher never contacts
Sony PSN.

## Build

All Windows compilation runs in GitHub Actions. Open **Actions → Build Windows → Run workflow** for a full distribution build. Pull requests run analysis, tests, and launcher compilation without downloading RPCS3.

Required distribution files are obtained from official RPCS3 release metadata during CI. PS3 firmware and games are never bundled.

## Firmware

First launch checks RPCS3's actual `dev_hdd0\home\00000001\exdata` directory
for installed firmware. Launcher downloads only verified Sony firmware to a
user-selected file and opens RPCS3's supported GUI installation flow. Firmware
is never bundled or downloaded by CI.

## Structure

- `src/PSNReborn.Desktop`: C# + Avalonia launcher
- `src/PSNReborn.Core`: settings, library, RPCS3, firmware, downloads and updates
- `installer/bootstrapper`: C# installer and upgrade/uninstall engine
- `apps/launcher`: preserved Flutter reference until final parity acceptance
- `packages/shared_ui`: shared theme and components
- `scripts`: CI packaging and validation
- `.github/workflows`: quality, build, and release automation

## Limitations

Installer signing, upstream RPCS3 endpoint changes, backend integration and
visual screenshot parity require release-specific validation. See
`docs/BUILDING.md` and `docs/PROGRESS.md`.
