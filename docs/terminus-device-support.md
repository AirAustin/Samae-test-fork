# Terminus device support

Samae vendors the Terminus engine from
[`Terminus-main-3`](https://github.com/Mikasa-san/Terminus) (the local
`Terminus-main-3` snapshot). This version derives target addresses from the
exact kernelcache and selects a carrier from the live ANE architecture. It does
**not** use a static runtime device-profile table.

Unknown or ambiguous kernel/ANE layouts fail before the first ANE model load.

## Hardware-validated device/build pairs

The upstream Terminus source records these pairs as having completed separate
hardware validation:

| Device | iOS version | Build |
| --- | --- | --- |
| iPad mini (A17 Pro, `iPad16,1`) | 27.2.1 | `24B156` |
| iPhone 11 (`iPhone12,1`) | 27.2.1 | `24B156` |
| iPhone 11 Pro (`iPhone12,3`) | 27.2.1 | `24B156` |
| iPhone 11 Pro Max (`iPhone12,5`) | 27.2.1 | `24B156` |
| iPhone SE (2nd generation, `iPhone12,8`) | 27.0.1 | `24A446` |
| iPhone SE (2nd generation, `iPhone12,8`) | 27.2.1 | `24B156` |
| iPhone 18 Pro (`iPhone19,2`) | 27.0.1 | `24A446` |
| iPhone Duo (`iPhone19,4`) | 27.1 | `24A94425` |

Runtime discovery can accept other exact layouts that satisfy its checks, but
these are the pairs with dedicated hardware validation recorded upstream.

## Samae integration

- Samae keeps its KPF patchfinder helper for the process/sandbox offsets used by
  `sandbox_token.m`; target selection itself is now handled by Terminus.
- Samae's sandbox-token issuance remains intact, using the zero-only write and
  the active Terminus carrier.
- The Terminus carrier templates are bundled as app resources, matching the new
  upstream layout.
- Samae's automatic hotd0g/Splork fallback remains in place if Terminus fails.
- KASLR slide recovery, kernelcache download/caching, and per-boot attempt
  protection are still handled by Terminus and the existing bridge.
