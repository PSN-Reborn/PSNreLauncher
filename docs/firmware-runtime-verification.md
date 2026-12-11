# Firmware runtime verification

Run `.github/workflows/firmware-runtime.yml` using workflow_dispatch. It downloads
official RPCS3 and resolves the PUP link from Sony's support page on a GitHub-hosted
Windows runner. It never uploads firmware or installed firmware files as release
assets. Diagnostic artifacts contain only text logs, source URL, checksum, and
version text.

## Current evidence

Run https://github.com/PSN-Reborn/PSNreLauncher/actions/runs/48814005044 failed
before RPCS3 installation. Downloading the Sony support page's PUP URL after
upgrading its HTTP scheme to HTTPS produced:

```text
The remote certificate is invalid according to the validation procedure:
RemoteCertificateNameMismatch
```

Allowing redirects did not fix it. Certificate checking stays enabled; the
workflow does not fall back to an unauthenticated HTTP download. This result
does not prove manual installation works or that the RPCS3 CLI completes an
installation. Neither automatic nor manual firmware installation has passed
runtime verification yet.

Next verification requires a working official HTTPS firmware endpoint, or a
separate manual-install runtime test using a legitimately obtained PUP. A PUP
magic/header check alone is not cryptographic authenticity verification.
