# PSN Reborn 2.0 migration

## Acceptance status

Hosted cross-platform builds, Windows package verification, and GUI firmware
installation passed. All seven reference screens have been compared at matching
sizes. Release approval and a live installed 2.x-to-newer update remain open.
Windows DPAPI session storage is implemented, with refresh covered by contract
tests.
Work branch: `rewrite/csharp-avalonia`. Preserved reference:
`archive/flutter-pre-2.0` at `f9d8d53233edab07b6d5c19a3d04c316a65550d5`.
Both branches pushed; main and published releases unchanged.

## Audited behavior and parity requirements

| Area | Existing implementation | Rewrite acceptance |
| --- | --- | --- |
| Navigation | Home, Games, Downloads, Firmware, Settings rail; separate onboarding route | Responsive rail/navigation, all actions connected |
| Appearance | Material 3 seed `#CBB8FF`; light/dark/system; Segoe UI Variable; 28px cards, 24px card padding, 40px page padding, 20px inputs, 52px pill buttons | Shared XAML tokens, interaction states, original branding, screenshot comparison |
| Library | PARAM.SFO parsing; EBOOT validation; sorted folder scan; PKG, decrypted ISO and RAP imports | Preserve roots and imports; add requested search/filter/icons without invented metadata |
| Preferences | `game_directories`, `setup_complete`, `theme_mode`, `download_history` via shared_preferences | Explicit non-destructive legacy import; atomic JSON writes |
| Downloads | Streaming; serialized queue; cancel/retry; persisted history | Bounded concurrency, validator-aware resume, integrity checks, real progress/speed |
| Firmware | Sony discovery, PUP validation, RPCS3 headless invocation, file checks | Separate file recognition and process exit outcome; supported verified install method |
| RPCS3 updates | SHA-256, ownership manifest, safe archive listing, staged directory swap, preserved user files, rollback | C# transaction and fault-injection regression coverage |
| Launcher updates | GitHub metadata/digest, installer handoff after process exit; portable manual replacement | Tested handoff and verified replacement payload |
| Installer | C# bootstrapper + Flutter wizard; registry/shortcuts; hash-owned uninstall; personal files retained | Avalonia wizard, self-contained payload, repair/upgrade/uninstall tests |
| Backend | PSNserver client core and optional settings UI | Real PSNserver OpenAPI only; optional offline operation |

Source references: `apps/launcher/lib`, `apps/installer/lib/main.dart`,
`packages/shared_ui/lib/shared_ui.dart`, `installer/bootstrapper`,
`scripts/apply_rpcs3_update.ps1`, `scripts/smoke_rpcs3_update.ps1`.

## Known baseline limitations

- RPCS3 0.0.44-20769 headless firmware install exits `0xC0000409` in clean,
  packaged and service invocations. Firmware 4.93 persists and is recognized by
  direct/package restarts. This is not clean process success.
- GUI installation experiment results still need collection. Test another
  pinned official binary if GUI path cannot complete cleanly. Do not extend
  crash-debugging infrastructure.
- No current fully verified Windows distribution. Previous quality failure:
  formatting in `runtime_test/firmware_comparison_test.dart`.
- Existing library lacks requested search/filter and actual game icons.
- Existing theme has no user-selectable accent or responsive bottom navigation.
- No tracked screen-reference screenshots found in file inventory; capture
  Flutter reference before removal. Existing source remains reference meanwhile.
- Bootstrapper now builds Avalonia setup payload; final signed-release review remains open.
- PSNserver README documents registration, login sessions, logout and own profile;
  explicitly says device authorization/OAuth/PKCE are not implemented.

## Decisions and evidence

- .NET release feed reports SDK `10.0.405`, LTS active through 2028-11-14.
- NuGet lists stable Avalonia `12.2.1`; validate compatibility in hosted CI.
- Material.Avalonia README advertises Material styles but does not establish
  Material 3 Expressive parity. Use focused supported Avalonia styling with
  centralized tokens; do not accept default Fluent appearance as migration.
- No local compilation or automated tests permitted.

## Checklist

- [x] Preserve reference branch and create isolated rewrite branch.
- [x] Audit main screens, key persistence formats, updater and installer.
- [ ] Complete remaining service/test/packaging audit and visual references.
- [x] Establish pinned .NET/Avalonia solution and hosted CI.
- [x] Port settings and legacy data migration with regression tests.
- [x] Port firmware, RPCS3 lifecycle and imports.
- [x] Port downloads, queue and resumable transfers.
- [x] Port transactional updater with rollback tests.
- [x] Port library and navigation/onboarding.
- [ ] Recreate and visually verify Material 3 themes and screens.
- [ ] Complete backend session persistence, secure credential storage and profile parity.
- [x] Verify custom installer, upgrades, uninstall and portable ZIP.
- [ ] Verify full bundled official RPCS3 and licenses.
- [ ] Remove Flutter only after parity; verify no distribution dependency remains.
- [ ] Final review, complete CI acceptance, release preparation.

Next: complete backend decision, visual comparison, license audit and final
artifact acceptance. No acceptance item may be marked complete from source
inspection alone.

## Implementation evidence

- `843be2e`: pinned .NET SDK, core solution, atomic settings store, legacy
  preference reader and four regression tests. Hosted run `48840465909`:
  Windows job `150178722230` and Ubuntu job `150178722711` passed.
  Windows log: build succeeded, 0 warnings/errors; 4 tests passed, 0 failed,
  0 skipped. Overall run cancelled by newer branch push before macOS ran.
- `97736ba`: library port queued in run `48840711884`; verification pending.
- Library port adds bounded SFO parsing, Unicode metadata, game icons when
  present, deterministic title ordering, cancellation and per-directory errors.
  Regression tests cover malformed offsets/keys and missing directories.
- Legacy preference reader is not yet wired to platform-specific discovery or
  download-history migration. Settings feature is not yet complete.
- Avalonia desktop, visual snapshots, updater, downloads, firmware, installer,
  package validation and release remain outstanding.

## Desktop implementation in progress

Avalonia 12.2.1 desktop now connects Home/Games/Settings to the settings and
library services. Folder picker persists roots; search filters real metadata;
theme buttons persist light/dark/system and apply native system tracking.
Material resources centralize light/dark colors, shapes, spacing and typography.
SimpleTheme supplies base control infrastructure; buttons and cards have explicit
PSN Material styling. This is not yet full visual parity: accent palettes, motion,
responsive navigation, focus treatments and remaining controls/screens need work.
Brand asset remains linked to original file until safe final cleanup.
Windows desktop opening and setup runtime checks later passed. Screenshot
comparison remains outstanding.

RPCS3 core now supports strict package validation, RAP validation and atomic
license copy, plus game executable launching through explicit process paths.
Download core streams to unique temporary files, reports measured progress,
hashes while writing, verifies trusted SHA-256, and atomically moves completion.
All reject invalid input before launching or modifying user data. Real RPCS3
process and HTTP integration remain hosted-only acceptance work.

Core verification: run `48840801038` at `326c3f8` passed Windows and Ubuntu
jobs for settings and library. macOS was queued when superseded by desktop push.
Desktop commit `0d0b65c` is in hosted run `48841275806`; result pending.

Firmware port now separates file validity, installer exit, fresh-process
recognition and restart exit. A recognized firmware with `0xC0000409` cannot
produce success. Synthetic regression fixtures contain no Sony firmware.
This is outcome/validation logic only; RPCS3 invocation and real-PUP runtime
acceptance still need implementation and verification.

Run `48841468247` at `fa35b15`: Ubuntu job `150182344992` passed
format/build/tests including Avalonia desktop compilation. Windows and macOS
were still running when inspected. This does not establish visual or packaged
runtime acceptance.

Ubuntu log confirms 14 passed, 0 failed, 0 skipped. One Avalonia warning
`AVLN5001` identified obsolete `TextBox.Watermark`; changed to the recommended
`PlaceholderText`. This correction requires the next hosted build.

Next process-lifecycle port: explicit installation paths, one owned process at
a time, argument-list launching, concurrent stdout/stderr streaming to files,
strict exit result, no arbitrary termination. Not yet connected to desktop or
verified with official RPCS3. External RPCS3 process exclusion for updater remains
outstanding. Next: inspect latest CI, connect lifecycle to game launch and firmware
UI, add real process integration coverage, then downloads and transactional updates.

`deb7ee8` connects Windows RPCS3 open/game/PKG/RAP actions and manual firmware
guidance to Avalonia. Firmware UI deliberately directs users to RPCS3's supported
GUI installer: the earlier GUI experiment timed out without completing, while
headless invocation is known to crash after extraction. Desktop methods report
nonzero process exits with diagnostic paths; no exit suppression exists.
Integration test now launches a real OS child (`cmd.exe`/`/bin/sh`) and verifies
working directory, stdout, stderr and exit code. Hosted run `48860760704`
passed Windows and Ubuntu: 24 tests passed, 0 failed, 0 skipped on each.
macOS was still queued when inspected. Earlier run `48859535880` passed all
three platforms at `781cc2b`. These runs do not verify packaged RPCS3.

Sony firmware download is restricted to one reviewed CDN path and pinned
SHA-256. It streams with real progress, validates the PUP header and leaves
installation to RPCS3's GUI. No Sony firmware is bundled. Hosted run
`48861282169` passed format/build/tests on Windows, Ubuntu and macOS; the
Windows job passed 29 tests. This does not exercise Sony's live download.
A verified automatic installer, ISO import,
download queue/resume/history, and release packaging remain open.

C# RPCS3 updater transaction now validates manifest ownership and SHA-256,
rejects unsafe paths and reparse points, preserves unowned user files, swaps
staged sibling directories, verifies post-swap content, and restores original
directory on validation failure. Tests cover preservation, modified owned-file
refusal, traversal refusal, and post-swap rollback. It accepts extracted trusted
payloads; 7z extraction, release metadata verification, process exclusion, and
installer packaging remain open. Hosted run `48862339618` passed all three
matrix jobs; Windows job `150256355438` passed 33 tests, none failed or skipped.

Rewrite workflow now publishes a self-contained Windows x64 Avalonia payload,
downloads and hashes official RPCS3 `0.0.44-20769` against the reviewed pin,
and produces a ZIP checked after Unicode-path extraction. Checksum and RPCS3
ownership verification are gated before artifact upload. This is a portable
candidate; setup, GUI runtime, and license review still need acceptance.

Windows ISO import core now uses read-only disk mounting, one-volume and
PS3_GAME structure checks, encoded noninteractive PowerShell, guaranteed
dismount, staged copy, and failure cleanup. Desktop picker wiring and hosted
hardware acceptance remain open.

C# download queue now persists atomic `download-history.json`, restores
interrupted tasks as cancelled, serializes writes, supports cancel/retry, keeps
one worker, and retains failure messages. Tests cover completion restoration and
corrupt-history preservation. Resume/range requests and desktop queue UI remain
open.

Follow-up fixes make cancellation per active task, prevent queue races, avoid
disposing shared cancellation state while worker is active, and keep persistence
safe during shutdown. Hosted verification of this correction is pending.

Legacy settings import is now wired before desktop initialization. It checks
Flutter's Windows roaming support location, imports theme, setup state and game
folders atomically, preserves source JSON, and never overwrites existing C#
settings. Explicit import tests cover Unicode data and destination precedence.

Desktop onboarding now opens when `SetupComplete` is false, supports game-folder
selection, persists completion atomically, and returns to Home. Hosted UI build
verification passed on Windows, Ubuntu and macOS in run `48881983755`.
Ubuntu and macOS each reported 39 passed, 0 failed, 0 skipped. This is build
evidence, not an interactive setup check.

Run `48864831923` failed on `DownloadQueue` JSON deserialization overload
resolution. `994c620` fixed the call, and all three verify jobs passed in
`48880558897`. Queue concurrency fixes also passed Windows and Ubuntu with
37 tests each in `48880961499`; a newer push cancelled its packaging job.

Rewrite CI builds the Avalonia `Setup.exe` (`de29555`) with the same Windows
payload as the portable ZIP. The installer keeps legacy build behavior behind
a separate build option. The smoke test covers install to a Unicode path,
shortcuts and registration, upgrade, locked-file rollback, uninstall, and save
retention. Packaging uploads both artifacts with SHA-256 only after the checks
pass. Run `48882311829` is the first hosted validation of this installer path.
Pushes no longer cancel in-flight package checks. Interactive setup, license
review and visual parity remain open.

Windows package evidence from run `48883391394`, job `150330593606`:
`PSN-Reborn-Windows-x64.zip` SHA-256
`4DA67BC9AFF849B682B4A78087D212B3B113BFE735FAE522C0144F5D86514EA7`;
243 RPCS3 files verified after Unicode extraction. Installer smoke passed
install, upgrade, locked-file rollback, uninstall, shortcut cleanup and user
save retention. Artifact upload completed. In newer run `48883813619`, Windows
job `150332073691` also opened both packaged windows and closed them with code
0. Install/upgrade/rollback/uninstall passed again. ZIP SHA-256:
`692CF3B36C5B275CC8E81BAF32834EB8570ABEEDA69F84F8CCC16B03E7173BCF`.
This does not exercise every GUI action or establish Material visual parity.

Settings UI now persists three Material accent seeds (`#CBB8FF`, blue,
green), applies accent resources at runtime, and preserves light/dark/system
theme behavior. Visual screenshot comparison remains open.

Download queue is now connected to desktop Downloads navigation. It restores
legacy Flutter `download_history`, preserves source preferences, enforces
HTTPS without URL credentials, shows state/progress/speed/error, and supports
cancel/retry. Desktop close awaits active download cleanup. Hosted compile and
queue tests pending for this change.

Queue now persists transfer IDs and resumes interrupted files with strong ETag
and `Content-Range` validation. Unsafe redirects and encoded range responses
are rejected. Launcher update catalog now validates GitHub repository asset URLs,
SHA-256 digests, release versions and redirect hosts before download; installed
launcher UI can stage verified Setup.exe and hand off after RPCS3 process
exclusion. Hosted verification pending.

Run `48885907404` passed 43 tests per hosted OS, including valid resume,
range ignored, and HTTP 416 fallback. Windows again verified both packaged
windows and installer operations; ZIP SHA-256
`1DF7456B56E55CAC87680F4F7157A6B831517FE5EBA8E3BA92E12683746BA0E3`.
Run `48886400321` passed the same matrix and Windows checks for launcher
update controls. This did not apply a live launcher update.

Commits `e85ded4`, `ea7f2fe` and `d105914` add a checksum-verified official
RPCS3 archive reader, portable update controls, About, and compact navigation.
Remaining update acceptance: apply a different official release asset through
the packaged launcher path and preserve installer ownership on installed copies.
Run `48888380637` exposed two archive-test issues: ZIP extraction required a
non-solid entry path, and macOS temp path `/var` is a compatibility link. Both
are fixed in later commits; official 7z extraction also raises SharpCompress's
LZMA2 limit to 256 MiB only after archive digest verification.

Earlier run `48881983755` downloaded the pinned RPCS3 and created the ZIP,
then stopped in the verifier because PowerShell treated `-and` as a
`Test-Path` parameter. The current verifier uses an explicit `-RequireSetup`
 switch and verifies both checksums in the final packaging step.

Run [48889105719](https://github.com/PSN-Reborn/PSNreLauncher/actions/runs/48889105719)
passed all three build/test jobs. Windows job `150350667129` passed 45 core tests
and separately applied the pinned official 7z to the staged portable layout,
checking Unicode save retention in the updated tree and backup. Windows artifact
`16576335884` passed distribution checks; ZIP SHA-256
`B04ACB6A66DB9D2F44B6D43352A2FD417402854FFA0EBB73D5AEF6E47BAA3BAD`.
This exercised a same-build archive replacement, not a live version change.
Onboarding now requires detected firmware files before completion, with a
separate defer action. Interactive acceptance remains open.

Run `48892224029` passed Ubuntu/macOS and 46 tests per matrix after adding
DPAPI-backed optional PSNserver session persistence. Windows reached package
smoke and exposed launcher close sequencing in the new update handoff check;
  the updated smoke now waits up to 30 seconds for Avalonia's asynchronous close.

Run [48893386126](https://github.com/PSN-Reborn/PSNreLauncher/actions/runs/48893386126)
at `045b411` passed 46 tests on Windows, Ubuntu and macOS. Windows job
`150365518295` passed the pinned official RPCS3 archive transaction, Setup
handoff with restart, installer ownership hashes, locked-file rollback,
uninstall and save retention. It opened the packaged launcher and Setup,
exercised navigation including compact Home, and ran packaged RPCS3
`0.0.44-20769-33afa21f Alpha` with exit code 0 from a Unicode path.
Windows artifact `16579427867` contains the portable ZIP, Setup.exe and
checksums. ZIP SHA-256:
`9BE830F6A7DE8C3812C2FCF5FA2E85D5B3E922D367C0BA0AD4B582A49088A6AF`.
Package verification checked 244 RPCS3 files and the bundled license texts.
Avalonia Home screenshots (wide and compact): artifact `16579382738`.
This handoff reused the current payload; stable GitHub release download and
cross-version update, full side-by-side Flutter comparison, and firmware GUI
install with clean exit remain separate acceptance checks.

Firmware run [48894244199](https://github.com/PSN-Reborn/PSNreLauncher/actions/runs/48894244199)
passed the live C# download of the pinned Sony PUP. Its headless RPCS3 job
failed with `-1073740791` (`0xC0000409`) after validating the firmware files.
That is a failed install invocation. The launcher continues to use the
supported GUI installation flow; no firmware is shipped in the distributions.

## Hosted acceptance follow-up

- [48901629258](https://github.com/PSN-Reborn/PSNreLauncher/actions/runs/48901629258)
  installed the published `v0.1.0` Setup and upgraded to Avalonia 2.0.
  Both migrated shortcuts started the new executable. Setup handoff restarted
  the launcher and preserved saves and ownership. Live GitHub asset discovery
  and download, and cross-version upstream RPCS3 replacement, also passed.
  This does not verify a 2.x launcher updating itself from an official newer
  release: `/releases/latest` still reports `v0.1.0`.
- [48903458349](https://github.com/PSN-Reborn/PSNreLauncher/actions/runs/48903458349)
  produced Windows ZIP and Setup artifact `16585121413`. Independent Ubuntu
  job `150404129675` downloaded and verified both SHA-256 checksums. The
  Windows GUI job reached the RPCS3 exit confirmation after firmware
  installation; clean exit and fresh launcher detection still require a pass.
- Screenshot review of `rewrite-ui` artifact `16585835874` confirmed that
  compact Avalonia now keeps navigation on the left and Setup starts with a
  firmware card. Differences remain in navigation icons, firmware actions,
  and screen composition. Flutter removal remains gated on parity acceptance.
- The `acceptance/official-rpcs3` branch tests pinned upstream RPCS3 separately
  from the fork rollout. A hosted pass on that branch does not validate a
  package produced with the fork.
- [48905543210](https://github.com/PSN-Reborn/PSNreLauncher/actions/runs/48905543210)
  confirmed that RPCS3 accepted the firmware and reported `Success!`. Cache
  generation then failed to create an OpenGL context and RPCS3 reported
  `0xC0000005`. Package SHA-256 verification and screenshot pairing passed
  independently. The next upstream run uses RPCS3's `Null` renderer only in
  the unpacked CI fixture, and still requires exit `0` and fresh detection.
- Early rewrite runs received HTTP 404 before the fork published its first
  Windows release. The fork is now live and the Windows packages below were
  built and verified with it.

## Passing Windows acceptance runs

- [48921289532](https://github.com/PSN-Reborn/PSNreLauncher/actions/runs/48921289532)
  at `583b3ca` passed all three OS jobs, screenshot pairing, and independent
  Windows package verification. Windows GUI smoke selected Light and Dark in
  the Settings theme dropdown and verified the rendered surfaces `#FAF6FC`
  and `#141218`. A fresh process restored Dark after a normal exit, including
  the dropdown selection and rendered surface. The dropdown then switched back
  to System. [Theme screenshots](https://github.com/PSN-Reborn/PSNreLauncher/actions/runs/48921289532/artifacts/16593387034)
  include both themes and the restored Dark frame.
- [48919916618](https://github.com/PSN-Reborn/PSNreLauncher/actions/runs/48919916618)
  at `cac5f65` passed Windows, Ubuntu, macOS, independent upload verification,
  and seven [Flutter/Avalonia comparisons](https://github.com/PSN-Reborn/PSNreLauncher/actions/runs/48919916618/artifacts/16593515240).
  Each desktop frame is 1008×689; compact Home is 684×511 on both sides.
  Frames are captured after the new page renders. Visual review confirmed the
  Setup footer is visible, Games and Downloads show their own pages, and
  Settings uses a theme selector. Differences remain where the rewrite has
  different controls: manual RPCS3 firmware picker, library search, expandable
  URL downloads, and optional PSNserver settings. Flutter remains active.
- Windows job `150456257387` confirmed RPCS3 exited `0` and the fresh packaged
  launcher detected firmware `04.9300`. Ubuntu job `150458870583` verified
  both files in [Windows artifact 16592893840](https://github.com/PSN-Reborn/PSNreLauncher/actions/runs/48919916618/artifacts/16592893840).
  ZIP SHA-256: `AFE7FC05A2BBA9A5F31163E5312BF3A0A94655891EF0988C02FB7BCB31408878`.
  Setup SHA-256: `0489D580117F3B01EBFE31E7BBA5A0D4A84CC5A29C3AFBA7A08CEDABD5E932D8`.

- [48914736984](https://github.com/PSN-Reborn/PSNreLauncher/actions/runs/48914736984)
  at `3d826b9` passed the Windows, Ubuntu and macOS matrix, independent upload
  verification and screenshot pairing. Windows ran 50 core tests, live release
  discovery/download, upstream-to-fork runtime replacement and installer smoke.
  With `kkerneldev/rpcs3` build `6307b3fe`, GUI installation reported `Success!`,
  cache generation finished, RPCS3 exited `0`, and a fresh packaged launcher
  detected firmware `04.9300`. The test copy uses the `Null` video renderer and
  Windows `XAudio2` for cache generation. Sony firmware is not packaged.
- Independent Ubuntu job `150442602308` checked both files in
  [Windows artifact 16589359402](https://github.com/PSN-Reborn/PSNreLauncher/actions/runs/48914736984/artifacts/16589359402)
  against its `SHA256SUMS.txt`. ZIP SHA-256:
  `0CFA052F7DF200F8A6595162041AE6DAA34B78C24B7D213D4B3DC48DCF0E88DC`.
  Setup SHA-256:
  `3DA4655DFEDCEE0F181D8282CFC55652B5C9EE2AF9F62A9A978486D6F0B543B9`.
- [48913101895](https://github.com/PSN-Reborn/PSNreLauncher/actions/runs/48913101895)
  at `32fcf7c` passed the same GUI acceptance with pinned upstream build
  `33afa21f`, as well as independent ZIP and Setup verification. This is the
  upstream baseline; the rewrite branch ships the fork.
- The earlier seven [comparison images](https://github.com/PSN-Reborn/PSNreLauncher/actions/runs/48914736984/artifacts/16591300761)
  show the compact left rail, firmware controls in Setup, launcher updates on
  Home, grouped Games actions, and RPCS3 updates above Appearance. Exact visual
  parity remains open: firmware uses the RPCS3 picker, Downloads has a URL entry
  form, and Settings includes launcher account controls. Flutter remains active.
- Live release discovery and digest-checked download passed, as did migration
  from published `v0.1.0` and Setup handoff with restart and save preservation.
  An installed 2.x launcher still cannot discover a newer public Setup because
  the repository's latest launcher release is `v0.1.0`.
