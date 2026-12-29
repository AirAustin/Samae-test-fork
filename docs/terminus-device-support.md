# Terminus device support

Terminus now runs the upstream Terminus ANE core as integrated by Cyanide. It
is one engine under `Sources/Access/Terminus`: `Engine/` contains the upstream
core and sealed templates, `TaskRop/` contains RemoteCall, and `kexploit/`
contains Cyanide's Terminus adapter, target table and sandbox helpers.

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
  run on an iPhone 16 specifically.
- iOS 27.0 through 27.2.1 are supported. iOS 27.3 fixed the ANE parser bug and
  the KASLR disclosure; those builds fall back to hotd0g/Splork.
- A13 targets (iPhone 11 family and iPhone SE 2) use the 39-bit Legacy
  RemoteCall path. Newer targets use the 42-bit Duo session path.
- Unknown devices or builds fail before the ANE chain starts.

## Bundled pieces

- The Terminus core in `Engine/`: ANE read/write, socket carrier, KASLR
  resolver, exact kernelcache loader, target profiles and the 12 sealed `.hwx`
  templates.
- Cyanide's Terminus adapter: kernel base/slide, read/write, kmax/exact writes,
  helper-process interface (disabled in Samae), 39-bit A13 session and the
  sandbox-extension/APFS ownership helpers.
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
- SpringBoard actions open a short RemoteCall session per action. The Terminus
  Extras page adds Cyanide's SBCustomizer, App Switcher Grid, iPad Dock, Locked
  App Previews, StatBar, NSBar, NiceBar Lite, Hide Home Bar and JIT Enabler.
- 3 App Bypass uses Cyanide's APFS ownership helper. Font Overwrite uses the
  Terminus kernel write path and keeps a backup of the original font.
- Samae's automatic hotd0g/Splork fallback remains in place if Terminus fails.
- If two Terminus starts in one app build are interrupted, automatic starts
  pause instead of repeating a possible kernel crash. **Test Access** clears
  that guard and retries; a new app build also starts with a clean slate.
