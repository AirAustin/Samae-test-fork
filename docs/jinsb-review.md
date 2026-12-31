# JinSB review and porting decisions

Reviewed [34306/jinsb](https://github.com/34306/jinsb) at tag **1.0.13**
(`6a774cb`) against Samae 3.8.4. The repository describes iOS 27.0–27.2.1 and
the betas from 27.0 beta 3 to 27.2.

## What was ported

1. **Terminus store-visibility timing** from `jinsb/terminus/krw/krw_ext.{h,m}`
   (GPL-3.0). After the bulk acknowledgement cache is frozen, Terminus probes
   three unsigned-max stores through `host_statistics64`. Only if all three
   probes complete does it replace the fixed waits:

   - a two-map exact store settle of 1.2 s becomes zero when stores are
     visible on return, otherwise three times the worst measured time plus
     20 ms, capped by the original 1.2 s;
   - the 1.5 s transport unload delay becomes the same calibrated bound when
     available.

   Missing or inconclusive probes keep the original fixed waits. The launch
   argument `--no-store-calibration` disables calibration entirely. Samae
   implementation: `Sources/Access/Terminus/Engine/Sources/KRW/SamaeTerminusStoreTiming.*`.
2. **Socket receive-tail visibility wait.** A two-map socket install now waits
   for the tail store before the next `send()`; previously it could consume a
   stale tail. This is the same fix as JinSB but uses Samae's calibrated wait.
3. **Complete 5 App Dock path.** The standalone action now uses SBCustomizer's
   all-scene dock patch for counts 4–7, so the iPhone Duo's per-scene floating
   Docks are reached. The Home Screen grid is untouched.
4. **Terminus beta-build fixes** from 1.0.13. The KASLR function-start scan
   accepts directly-called functions without a `bti c` landing pad, the host
   statistics scan recognises the 27.0-beta `umaddl` signature, and
   `KRWContext` rejects the first two iOS 27.0 beta builds before kernel work
   because their ANE driver takes two more objects from the forged context.

Samae's Terminus core was not replaced. JinSB contains an older upstream
snapshot plus local KPF/krw_ext code; Samae's ab98ffe-based core already has
newer device manifests, derived RemoteCall layouts, MTE handling, Duo
sessions, A13 legacy support and sandbox grants. JinSB's app is faster because
it injects a small set of native hooks once, not because its KRW primitive is
newer.

## Feature coverage

| JinSB feature | Samae status |
|---|---|
| NetHUD | Core covered by NSBar, StatBar and NiceBar Lite network-speed items. Samae does not duplicate JinSB's Duo status-cluster placement. |
| 2nd (date under clock) | Missing as an exact two-line clock. Samae can change the clock format and can place separate date/time text through NiceBar Lite, but has no two-line attributed clock. |
| MilkyWay | Missing. Floating windows require custom SpringBoard classes, scene forcing and lifecycle hooks. |
| Atria | Partial. SBCustomizer and Layout Extras cover grid rows/columns, dock count, icon scale, padding, hide labels, page dots and page arrangement. The Atria editor and its label/page-blur/per-page extras are missing. |
| Dock5 | Covered by SBCustomizer's floating-Dock path; the standalone 5 App Dock action now uses it too. |
| DuoMirror | Missing. The left-edge dock/grid part is implementable through existing setters; Reachability needs custom gesture callbacks inside SpringBoard. |
| Cylinder | Present with the same effect set and integration lineage. |
| ClearDock | Covered by OneShot → Hide Dock Background, including the glass and shadow. There is no separate shadow-only switch. |
| LabelFade | Partial. Samae fully hides labels; it has no intermediate opacity slider. |
| NoPageDots | Present through OneShot. |
| Tweak Sources | Equivalent feature with a different JavaScript API; JinSB packages are not drop-in compatible. |

## Why the rest was not imported

JinSB's remaining differences need its custom native hook channel: methods
are hooked through an exception port on SpringBoard's main thread, tweak
classes are mirrored into SpringBoard, and compiled tweak code runs through a
shared call pump. Samae's default architecture is Terminus RemoteCall, which
can call existing SpringBoard functions but cannot install new callbacks or
classes there. Importing the hook channel would mean porting JinSB's custom
injection bootstrap, replacing or mutually excluding Samae's Duo session, and
extending it beyond JinSB's arm64e/iOS 27 support. That is a separate
high-risk project, not a feature port.

The JinSB runtime files (`Inject.m`, `Pump.m`, `Hook.m`, `Bridge.m`,
`TweakRT.m`, `RLTweak.h`, `tools/tweak_asm.py`) have no explicit licence in
tag 1.0.8. The runtime was therefore not copied. The NetHUD, 2nd, MilkyWay,
Dock5 and DuoMirror tweak source folders likewise have no licence file; their
code was not copied, and their unsupported exact features were not recreated
as approximations. Atria is GPL-3.0, but its editor and visual extras have the
same hook-runtime dependency. Samae's existing independent implementations
were kept.

The only copied code is the GPL-3.0 Terminus timing extension and the
GPL-3.0 Terminus beta-build fixes. Attribution is in
`Sources/Access/Terminus/Engine/PROVENANCE.txt` and
`THIRD_PARTY_NOTICES.md`.

## 1.0.13 runtime updates

1.0.9–1.0.13 also changed JinSB's runtime: improved forwarded-method type
lookup for hosted scenes, a faster Atria slider update, pointer
pass-through in JavaScript, settings backup, MilkyWay's "Open in Window"
action and the landscape window orientation fix, NetHUD's top-line
persistence, and 2nd's clock matching for seconds. These changes remain in
the unlicensed runtime/tweak tree and were not copied. Samae's native hook
runtime, MilkyWay, Atria and DuoMirror integration is pending explicit
permission from the JinSB author; the user is obtaining that permission.
