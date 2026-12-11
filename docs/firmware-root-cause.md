# Firmware investigation: RPCS3 0.0.44-20769

## Evidence collected

GitHub Actions run [48837472787](https://github.com/PSN-Reborn/PSNreLauncher/actions/runs/48837472787),
commit `60c9e9f`, used official tag
`build-33afa21ffc9df88724b54fe610661dff569353ef`.

- Archive SHA-256: `5D92183594E983C454C296B87EE41FDADFC7C714A9A7D9F5B7DA87D9295A497C`
- Shared PUP SHA-256: `158471FD834F8EA8036136B6AAB43CD86C7BA73D79CA30E0AF3C0FE0001CF365`

| Scenario | Observed installation result |
| --- | --- |
| Clean official executable, direct invocation | Exit `-1073740791`; destructor verification failure |
| Executable extracted from actual launcher ZIP | Same exit and verification location |
| Launcher Dart service against independent ZIP extraction | Same exit; strict service reports failure; new service detects `release:04.9300:` |

`Compare-Object` on the three payload hash inventories found only the additional
`distribution-files.json` in packaged copies. All official payload file hashes
matched. Direct and packaged stderr both identify
`stx::manual_typemap<void,33554432,128>::~manual_typemap`,
`rpcs3/util/fixed_typemap.hpp:220`.

Both direct and packaged fresh headless restart logs contain
`SYS: Firmware version: 4.93`. Those restarts also exited `-1073740791`.
Recognition is established for those two scenarios, not healthy process shutdown.
The launcher scenario has service rediscovery only, not its own restart proof.

## Source correlation, not a debugger stack

At the exact upstream source commit, the `manual_typemap` destructor asserts
`ensure(!m_info)`. `clear()` resets `m_info` to null. The non-GUI installation
branch in `rpcs3.cpp` calls `InstallPup(nullptr, ...)` and returns immediately.
This supports an upstream object-lifecycle failure on the headless exit path.
It does not identify which object or cleanup ordering caused the failure.

Sources:

- https://github.com/RPCS3/rpcs3/blob/33afa21ffc9df88724b54fe610661dff569353ef/rpcs3/util/fixed_typemap.hpp
- https://github.com/RPCS3/rpcs3/blob/33afa21ffc9df88724b54fe610661dff569353ef/rpcs3/rpcs3.cpp

## Limits and next evidence

Run `48837472787` had formatting-object noise in its hash summary and copied
the installation log after restart. File inventories and stderr remain usable;
later harness changes preserve separate logs and readable hashes.

No crash dump / debugger stack has yet been captured. Loaded-module sampling is
not a complete loader trace. Launcher service testing is not a packaged Flutter
GUI interaction test. Prior statements that the root cause was fully established
were too strong: the crash reproduces outside packaging and Flutter, but a
regression boundary and complete teardown mechanism remain unproven.

The GUI `--installfw` experiment is diagnostic only. A GUI process remaining
open or terminated by the harness is not an installation success. No runtime
fix, exception-code suppression, or firmware modification is authorized by
these findings. Strict launcher success checks remain unchanged.
