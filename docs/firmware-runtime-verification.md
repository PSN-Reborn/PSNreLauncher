# Firmware runtime verification

Run `.github/workflows/firmware-runtime.yml` using workflow_dispatch. It downloads
official RPCS3 and resolves the PUP link from Sony's support page on a GitHub-hosted
Windows runner. It never uploads firmware or installed firmware files as release
assets. Diagnostic artifacts contain only text logs, source URL, checksum, and
version text.

## Current evidence

Dependency diagnostics from run `48823158981` show a direct dependency on
`vulkan-1.dll`, absent from the official RPCS3 archive. The CI-only runtime check
now supplies the x64 Vulkan loader from the signed LunarG SDK, version
`1.4.363.1`. This is a hypothesis to test, not proof of a successful installation.

RPCS3's `rpcs3.cpp` handles `--headless --installfw` in its non-GUI branch
by calling `main_window::InstallPup(nullptr, ...)` and returning afterwards.
Both the launcher and runtime workflow retain this supported argument pair.

HTTP run https://github.com/PSN-Reborn/PSNreLauncher/actions/runs/48820787975
downloaded the official PUP and passed its header check. RPCS3 then exited with
`-1073741515` (`0xC0000135`, missing DLL) before firmware installation.
The runtime workflow now installs the signed Microsoft Visual C++ x64 runtime
before starting RPCS3. A successful installation is still required; downloading
the PUP alone does not verify the firmware workflow.

## Earlier HTTPS failure

Run https://github.com/PSN-Reborn/PSNreLauncher/actions/runs/48814005044 failed
before RPCS3 installation. Downloading the Sony support page's PUP URL after
upgrading its HTTP scheme to HTTPS produced:

```text
The remote certificate is invalid according to the validation procedure:
RemoteCertificateNameMismatch
```

Allowing redirects did not fix it. Following explicit user approval, the
workflow now preserves Sony's HTTP link retrieved from its HTTPS support page.
HTTP does not authenticate downloaded firmware bytes. This earlier result
does not prove manual installation works or that the RPCS3 CLI completes an
installation. Neither automatic nor manual firmware installation has passed
runtime verification yet.

Next verification requires a working official HTTPS firmware endpoint, or a
separate manual-install runtime test using a legitimately obtained PUP. A PUP
magic/header check alone is not cryptographic authenticity verification.
