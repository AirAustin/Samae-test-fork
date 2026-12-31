# JinSB review and porting decisions

Reviewed [34306/jinsb](https://github.com/34306/jinsb) at tag **1.0.13**
(`6a774cb`) against Samae. The repository describes iOS 27.0–27.2.1 and
the betas from 27.0 beta 3 to 27.2.

## 3.8.6: native runtime embedded

Samae 3.8.6 embeds JinSB 1.0.13's native hook runtime and its tweaks as a
separate `JinSBNative.framework`. The user confirmed the author's permission:
34306 said it was no problem in a face-to-face conversation. Upstream tag
1.0.13 declares **no explicit licence** for the runtime, MilkyWay, DuoMirror,
NetHUD, 2nd, Dock5 or the built-in JavaScript source. Those parts are included
on that stated permission and are not presented as GPL-licensed. Atria is
GPL-3.0, Cylinder is AGPL-3.0, and the Cylinder scripts, Lua,
libgrabkernel2 and partial are MIT. Samae's own Terminus core is not replaced.

The framework contains:

- **Runtime:** `Inject`, `Pump`, `Hook`, `Bridge`, `TweakRT`, `RLtweak`, the
  call-pump support, `Prefs`, `Sources`, `Script`, the UI controllers,
  `Respring` and `SelfTest`.
- **Kernel engine:** JinSB's `terminus/` snapshot and sealed `.hwx` templates.
- **Tweaks:** MilkyWay, Atria, DuoMirror, Dock5, 2nd, NetHUD, Cylinder, the
  self-test and the built-in JavaScript source (ClearDock, LabelFade,
  NoPageDots).
- **Embedding adaptation:** `JinSBFramework.h/.m` resolves the framework's own
  Mach-O header and resource bundle. `TweakRT`, `Bridge` and `Inject` use the
  framework header; `Sources`, `Respring`, `cylinder_recorder` and
  `ViewController` use the framework bundle. The CydiaSubstrate linker options
  were removed from the generated tweak assembly because `Hook.m` supplies the
  API. JinSB's app entry points (`main.m`, `AppDelegate`, `SceneDelegate`,
  storyboards) are not part of the framework.
- **Runtime isolation:** six Objective-C classes that both trees define
  (`KRWContext`, `KRWTransport`, `KRWModelLoadResult`, `KRWModelUnloadTicket`,
  `Partial`, `PartialOrderedMutableDictionary`) are prefixed with `JinSB` in
  the embedded copy, and its `NSValue` category is renamed. JinSB's SIGTERM
  cleanup from its app delegate is installed by the facade when native mode is
  prepared; `applicationWillTerminate` also removes the hooks.

Native mode:

- **Entry:** Tools → Tweaks & Sources → JinSB Native Runtime.
- **Opt-in and mutually exclusive.** Starting it stops Samae Live Tweaks,
  releases Samae's Terminus kernel session and disables Samae's Terminus routes
  for the rest of the process. Both engines use SpringBoard's exception/hook
  channel, so they must not run together.
- **Process-scoped.** JinSB cannot remove its hook channel without ending the
  process. Closing the JinSB screen after injection leaves the hooks installed.
  Terminate Samae to return to normal mode; the next launch starts without
  JinSB's runtime. `applicationWillTerminate` asks JinSB to remove all hooks
  first.
- **Requirements and risk.** It needs arm64e and the iOS 27.0–27.2.1 range
  JinSB targets. A bad hook can freeze or restart SpringBoard. This build has
  compile and static validation only; no physical-device run was possible.

## What else was ported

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
| NetHUD | Bundled as JinSB's native tweak in JinSB Native Runtime. Samae's own NSBar, StatBar and NiceBar Lite network items remain separate. |
| 2nd (date under clock) | Bundled with the native runtime. Samae still has no separate built-in two-line attributed clock outside that mode. |
| MilkyWay | Bundled with the native runtime. |
| Atria | Bundled with the native runtime. Samae's own SBCustomizer and Layout Extras remain for the non-native route. |
| Dock5 | Covered by SBCustomizer's floating-Dock path and also bundled with the native runtime. |
| DuoMirror | Bundled with the native runtime. |
| Cylinder | Present with the same effect set and integration lineage; also bundled with the native runtime. |
| ClearDock | Covered by OneShot → Hide Dock Background, and bundled as JinSB's JavaScript source. |
| LabelFade | Bundled as JinSB's JavaScript source. |
| NoPageDots | Present through OneShot, and bundled as JinSB's JavaScript source. |
| Tweak Sources | Equivalent feature with a different JavaScript API; JinSB packages are not drop-in compatible. The JinSB source screen is bundled in native mode. |

## Why the hook runtime was not imported at first

Samae 3.8.4 and 3.8.5 did not copy the runtime. It has no explicit licence in
tag 1.0.13, and the hook channel is a separate high-risk architecture:
methods are hooked through an exception port on SpringBoard's main thread,
tweak classes are mirrored into SpringBoard, and compiled tweak code runs
through a shared call pump. Samae's default Terminus RemoteCall can call
existing SpringBoard functions but cannot install new callbacks or classes
there.

Rather than replace Samae's Duo session, 3.8.6 embeds JinSB's runtime in its
own framework and makes the two modes mutually exclusive. Samae's Terminus
route, Live Tweaks and RemoteCall-based SpringBoard tools stay off while native
mode runs. Samae's existing independent implementations were kept.

Attribution is in `Sources/Access/JinSBNative/NOTICE-JinSB.txt` and
`THIRD_PARTY_NOTICES.md`.

## 1.0.13 runtime updates

1.0.9–1.0.13 also changed JinSB's runtime: improved forwarded-method type
lookup for hosted scenes, a faster Atria slider update, pointer pass-through
in JavaScript, settings backup, MilkyWay's "Open in Window" action and the
landscape window orientation fix, NetHUD's top-line persistence, and 2nd's
clock matching for seconds. These changes are included with the embedded
1.0.13 runtime.
