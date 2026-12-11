# PSN Reborn

Material 3 Expressive Windows launcher for RPCS3.

## Status

Early development. Launcher foundation, RPCS3 discovery, firmware state checks, local library scanning, settings persistence, and CI packaging are implemented. PSN backend is not implemented and the project never contacts Sony PSN.

## Build

All Windows compilation runs in GitHub Actions. Open **Actions → Build Windows → Run workflow** for a full distribution build. Pull requests run analysis, tests, and launcher compilation without downloading RPCS3.

Required distribution files are obtained from official RPCS3 release metadata during CI. PS3 firmware and games are never bundled.

## Firmware

First launch checks RPCS3's actual `dev_hdd0\home\00000001\exdata` directory for installed firmware. Firmware installation integration is under development; no firmware is bundled or downloaded by CI.

## Structure

- `apps/launcher`: Windows launcher
- `apps/installer`: Material 3 installer UI payload
- `packages/shared_ui`: shared theme and components
- `scripts`: CI packaging and validation
- `.github/workflows`: quality, build, and release automation

## Limitations

Installer bootstrapper signing, upstream RPCS3 endpoint changes, and future PSN services require release-specific validation. See `docs/BUILDING.md`.
