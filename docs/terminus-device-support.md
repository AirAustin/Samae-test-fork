# Terminus device support

Terminus has one kernel backend, in `Sources/Access/Terminus`. It uses a
profile-driven F2/ANE kernel read/write stack and no longer includes the old
KPF/libgrabkernel engine or a duplicate SpringBoard demo.

## Signed offset profiles

- Terminus downloads an Ed25519-signed profile for the exact `hw.machine` and
  build (`<machine>-<build>.signed.v4.json`) from the upstream profile service.
- The profile is verified with the embedded public key and cached under
  `Library/Caches/offsets_profiles`. Unsigned, invalid, or mismatched profiles
  are rejected and never overwrite a valid cache.
- There is no bundled or hardcoded offset table. A machine/build pair works
  when the upstream service publishes a signed profile for it, so support
  tracks the published profiles rather than a fixed list in Samae.
- The first run for a new machine/build needs network access to fetch the
  profile. Later runs use the verified cache.

## What is included

- The F2 ANE kernel read/write stack, its Terminus runtime, and the
  signed-profile loader.
- All 30 `.hwx` templates in `Sources/Access/Terminus/Templates`.
- A task-ROP RemoteCall layer, the SpringBoard runtime actions used by the
  Terminus-only tools, and the APFS ownership and VM-map file-write helpers.
- The upstream-derived kernel files are AGPL-3.0-only and are marked with
  SPDX headers. See the credits in the repository README.

## Kernel safety behavior

- The real Terminus ANE-direct/bulk runtime is only selected for verified
  non-hybrid profiles. Unsafe profiles, 27.3 fixed-kext hybrid geometries,
  wide-VA, and MTE targets fall back to the legacy F2 ANE path.
- `h12` hardware selects the `h12` family with an `h17` fallback; MLIR clone
  decoding and ANE model lookups have null guards.
- Kernel self-tests on wide-VA/MTE targets perform read-only checks and skip
  destructive scratch writes.

## Samae integration

- `TerminusAccess` fetches and verifies the profile before starting the kernel
  session, then issues the same `/` and `/private/var` sandbox tokens Samae
  already used. Token caching and the per-boot attempt guard are unchanged.
- The Terminus-only tool groups are shown only while Terminus access is actually
  active. They disappear after a Terminus failure or hotd0g/Splork fallback.
- SpringBoard runtime actions open a short Terminus kernel + RemoteCall session
  per action. Font Overwrite uses the current vm_map_entry layout; 3 App
  Bypass uses the APFS fsnode ownership helper.
- Samae's automatic hotd0g/Splork fallback remains in place if Terminus fails.
