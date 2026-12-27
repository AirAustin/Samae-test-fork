# Terminus device support

Samae vendors the device-support table from
[`Mikasa-san/Terminus`](https://github.com/Mikasa-san/Terminus) at commit
[`74ba6ab`](https://github.com/Mikasa-san/Terminus/commit/74ba6ab5ba67ebc14843ee7e51b99c8c42cd2f8d).

Support is tied to an exact device and OS build, not an iOS version alone.
Terminus only loads a matching profile; an unknown device/build combination
fails before ANE initialization. The status describes how far that port has
been validated:

- **runtime-validated** — tested on that exact device and build
- **offsets-verified** — kernel offsets verified, hardware run not recorded
- **candidate** — static port, not yet validated on hardware

| Device | iOS version | Build | Status |
| --- | --- | --- | --- |
| iPhone 11 (`iPhone12,1`) | 27.2 | `24B119` | runtime-validated |
| iPhone 11 (`iPhone12,1`) | 27.2.1 | `24B156` | runtime-validated |
| iPhone 11 Pro (`iPhone12,3`) | 27.2.1 | `24B156` | runtime-validated |
| iPhone SE (2nd generation) (`iPhone12,8`) | 27.0.1 | `24A446` | runtime-validated |
| iPhone SE (2nd generation) (`iPhone12,8`) | 27.2.1 | `24B156` | runtime-validated |
| iPhone 13 Pro (`iPhone14,2`) | 27.0.1 | `24A446` | runtime-validated |
| iPhone 13 Pro Max (`iPhone14,3`) | 27.0.1 | `24A446` | runtime-validated |
| iPhone 13 mini (`iPhone14,4`) | 27.2 | `24B119` | runtime-validated |
| iPhone 13 (`iPhone14,5`) | 27.2.1 | `24B156` | runtime-validated |
| iPhone 14 (`iPhone14,7`) | 27.0.1 | `24A446` | candidate |
| iPhone 14 Pro (`iPhone15,2`) | 27.0.1 | `24A446` | runtime-validated |
| iPhone 14 Pro (`iPhone15,2`) | 27.2 | `24B119` | runtime-validated |
| iPhone 14 Pro (`iPhone15,2`) | 27.2.1 | `24B156` | offsets-verified |
| iPhone 14 Pro Max (`iPhone15,3`) | 27.2.1 | `24B156` | runtime-validated |
| iPhone 15 Pro (`iPhone16,1`) | 27.0.1 | `24A446` | runtime-validated |
| iPhone 15 Pro (`iPhone16,1`) | 27.2.1 | `24B156` | runtime-validated |
| iPhone 15 Pro Max (`iPhone16,2`) | 27.0.1 | `24A446` | runtime-validated |
| iPhone 16 Pro (`iPhone17,1`) | 27.0.1 | `24A446` | runtime-validated |
| iPhone 16 (`iPhone17,3`) | 27.0.1 | `24A446` | candidate |
| iPhone 16e (`iPhone17,5`) | 27.0.1 | `24A446` | runtime-validated |
| iPhone 17 Pro (`iPhone18,1`) | 27.0.1 | `24A446` | runtime-validated |
| iPhone 17 Pro (`iPhone18,1`) | 27.2.1 | `24B156` | runtime-validated |
| iPhone 17 Pro Max (`iPhone18,2`) | 27.0.1 | `24A446` | runtime-validated |
| iPhone 17 Pro Max (`iPhone18,2`) | 27.2.1 | `24B156` | runtime-validated |
| iPhone 17 (`iPhone18,3`) | 27.2 | `24B119` | runtime-validated |
| iPhone 17 (`iPhone18,3`) | 27.2.1 | `24B156` | runtime-validated |
| iPhone Air (`iPhone18,4`) | 27.2.1 | `24B156` | runtime-validated |
| iPhone 18 Pro (`iPhone19,2`) | 27.0.1 | `24A446` | runtime-validated |
| iPhone 18 Pro Max (`iPhone19,3`) | 27.0.1 | `24A446` | runtime-validated |
| iPhone Duo (`iPhone19,4`) | 27.1 | `24A94232` | runtime-validated |
| iPhone Duo (`iPhone19,4`) | 27.1 | `24A94425` | offsets-verified |
| iPhone Duo (`iPhone19,4`) | 27.2.1 | `24B91034` | runtime-validated |
| iPad mini (A17 Pro) (`iPad16,1`) | 27.2.1 | `24B156` | runtime-validated |
| iPad Pro 12.9-inch (6th generation) (`iPad14,5`) | 27.0.1 | `24A446` | runtime-validated |

The vendored source also contains an offsets-verified `iPhone19,4` / `24C65`
profile. It is outside the supported **iOS 27.0–27.2.1** range because iOS 27.3
fixes the ANE parser issue, so Samae does not use it.

`24A94232` is the factory-preinstalled 27.1 build. It has no public firmware
asset, so Terminus downloads the `24A94425` kernelcache for KASLR; the two builds
share the same XNU kernel and `arm64e.x1` layout.
