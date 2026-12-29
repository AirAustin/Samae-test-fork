# Terminus device support

Terminus now runs the Terminus integration from Cyanide's
`test/beta-6-test2` (commit `599427b`, which includes `test/beta-6-test1` at
`8fc7264`). Everything is under `Sources/Access/Terminus`: `Engine/` contains
the upstream ANE core, `Engine/resources/` holds the sealed model files,
`TaskRop/` contains RemoteCall, and `kexploit/` contains Cyanide's full exploit
entry point, adapter, persistence, device prober, target table and sandbox
helpers.

## Target selection

- Cyanide's exact machine/build table in `kexploit/terminus_backend.m` is the
  gate. An iPhone is admitted only when both its kernel offsets and its
  RemoteCall/ANE geometry were ported for that exact build.
- The first run downloads and caches the exact kernelcache with libgrabkernel2.
  Terminus derives its carrier plan and KASLR slide from that kernelcache and
  the live kernel/ANE geometry; Cyanide still gates its fixed offset and
  RemoteCall rows by the exact machine/build.
- `iPhone17,3` (iPhone 16) on 27.0.1 / `24A446` is in Cyanide's manifest and
  shares the `iPhone17,1`/`iPhone17,2` kernelcache and RemoteCall layout.
  Cyanide's validation notes mark the profile as field-matched but not yet
  run on an iPhone 16 specifically. The test branch caps this model's KASLR
  memory hold at 2560 MB and uses the corrected two-map zero carrier for
  `iPhone17,3` on 27.2.1 / `24B156`.
- `test/beta-6-test1` adds live PID-hash process lookup. Samae finds itself,
  SpringBoard and other processes through the kernel's process table first;
  recorded allproc/kernproc addresses remain a fallback. This fixes process
  resolution on targets without a usable recorded address.
- The branch also adds iPad Air 5 (M1) Terminus/RemoteCall profiles and the
  iPadOS 27.0 `24A437` alias. Samae carries those runtime files and profiles;
  its shipping app target remains iPhone-only.
- iOS 27.0 through 27.2.1 are supported. iOS 27.3 fixed the ANE parser bug and
  the KASLR disclosure; those builds fall back to hotd0g/Splork.
- iOS 27.0 through 27.2 **beta** iPhone builds get kernel access and file
  tools only, matching Cyanide. They are admitted without using final-build
  offsets; SpringBoard tweaks stay unavailable and report that clearly.
- Device builds must be **arm64e**, matching Cyanide. `project.yml` and
  `scripts/build-ipa.sh` enforce that architecture because Cyanide's Terminus
  and RemoteCall code uses arm64e/PAC paths.
- **A18, A18 Pro and M4** devices require a user-started fresh chain. Cyanide
  documents about a 50/50 restart risk for a fresh run on those chips, so
  Samae never starts one automatically. Cached Terminus tokens are still used
  automatically for file access for the rest of the boot. An explicit **Run
  Terminus** or confirmed **Test Access** on these chips always establishes the
  kernel backend, even if cached tokens exist, so SpringBoard tools have an
  authorized session.
- A13 targets (iPhone 11 family and iPhone SE 2) use the 39-bit Legacy
  RemoteCall path. Newer targets use the 42-bit Duo session path.
- Unknown devices or builds fail before the ANE chain starts.

## Bundled pieces

- The Terminus core in `Engine/`: ANE read/write, socket carrier, KASLR
  resolver, exact kernelcache loader and target profiles. The 13 sealed `.hwx`
  templates live in `Engine/resources/` and match Cyanide byte-for-byte.
- Cyanide's complete exploit layer in `kexploit/`: `kexploit_opa334.m`,
  `persistence.m`, `terminus_backend.m`, the live PID-hash lookup
  (`terminus_proc_lookup.h`), beta-build gate (`terminus_beta_build.h`),
  process and kernel helpers, the exact profile manifest and the
  sandbox-extension/APFS ownership helpers.
- Cyanide's device prober in `kexploit/terminus_prober.{h,m}` and the
  `machine_info.h` CPU-family names.
- Terminus's analysis tooling, including all 93 device-profile JSON records, in
  `tools/terminus/`, and Cyanide's VPhone debug bridge assets in
  `vphone-assets/`. The runtime does not load `tools/terminus/device_profiles`;
  its exact profile manifest is `kexploit/target_profile.m` and all 108 rows
  are present.
- RemoteCall: the 42-bit session, A13 legacy session, PAC and exception setup,
  and Cyanide's remote Objective-C helpers.
- The Terminus kernel core is GPL-3.0. The adapted Cyanide and lara-f2 tweak
  sources are AGPL-3.0-only; see the credits and license notes in the README.

## Samae integration

- `TerminusAccess` starts the Cyanide Terminus backend, then uses
  `terminus_sbx_escape()` to issue and consume read-write sandbox tokens for
  `/` and `/private/var`. Tokens are cached per boot by that helper.
- The Terminus-only tool groups are shown only while Terminus access is actually
  active. They disappear after a Terminus failure or hotd0g/Splork fallback.
- SpringBoard actions use Cyanide's `TerminusDuoGeneralSessionStart` on
  42-bit targets and call `TerminusDuoGeneralSessionStop` immediately after the
  action. A Duo session holds SpringBoard's main thread between calls; leaving
  it open freezes SpringBoard. Only the A13 route uses the legacy
  `RemoteCallSession` constructor. This is the same path that makes Hide Labels
  and the other SpringBoard tweaks work in Cyanide; a raw legacy RemoteCall
  constructor cannot open that session on these targets.
- Terminus's Duo worker accepts one session per app process. After a static
  SpringBoard tweak closes its session, reopen Samae before running another
  SpringBoard tweak. The applied tweak remains in SpringBoard.
- The Terminus Extras page adds Cyanide's SBCustomizer, App Switcher Grid, iPad
  Dock, Locked App Previews, StatBar, NSBar, NiceBar Lite, Hide Home Bar and
  JIT Enabler.
- The KASLR search now caps iPhone 16/16 Plus/16e at 2560 MB, caps other 8 GB
  phones at 5 GB where no explicit limit exists, and releases up to 256 MB
  faster under memory pressure. The iPhone 16 27.2.1 target uses the two-map
  zero carrier from PR #156.
- Arrange Pages removes empty trailing Home Screen pages after redistributing
  icons, as in Cyanide `c38c2e2`.
- 3 App Bypass uses Cyanide's APFS ownership helper. Font Overwrite uses the
  Terminus kernel write path and keeps a backup of the original font.
- Samae's automatic hotd0g/Splork fallback remains in place if Terminus fails.
- Before iOS can suspend or terminate Samae, the app stops the active Duo/A13
  SpringBoard session and restores the Terminus socket carrier through
  `kexploit_terminal_cleanup()`. Background cleanup runs after a ten-second
  grace period; termination cleanup is synchronous. The same cleanup also runs
  before a respring: SpringBoard is about to restart, so the app can be torn
  down before the background timer fires. Respring requests therefore show a
  preparing overlay until the kernel session is released. This is Cyanide's
  `2a79990` lifecycle fix, preventing the post-exit `sbflush`
  (`uipc_socket2.c`) kernel panic.
- Device entitlements mirror Cyanide's capability set while retaining Samae's
  App Group and Terminus/IOKit entitlements. Application/team identifiers and
  keychain groups are supplied by the signing profile.
- If two Terminus starts in one app build are interrupted, automatic starts
  pause instead of repeating a possible kernel crash. **Run Terminus** or
  **Test Access** clears that guard (with confirmation on A18/M4); a new app
  build also starts with a clean slate.
- `tests/terminus-profiles/test_profiles.py` verifies all 13 template hashes
  and all 108 exact machine/build identity rows.
