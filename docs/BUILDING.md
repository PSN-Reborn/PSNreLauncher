# Building

Windows builds run on GitHub-hosted `windows-2022` runners. Local Flutter, Dart, CMake, and MSBuild installs are not required.

Pull requests run format, analysis, tests, and Windows compilation. Pushes to `rewrite/csharp-avalonia` and manual runs retrieve the PSN Reborn RPCS3 fork Windows x64 release, stage it once, and create the portable archive. `scripts/download_rpcs3.ps1` records asset URL, tag, and SHA-256 in the staging directory.

The current workflow produces a portable ZIP. The Flutter installer UI is built and validated as a separate component. `Setup.exe` is not published until native bootstrapper integration and installation smoke tests are complete.
