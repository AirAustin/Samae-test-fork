#!/usr/bin/env python3
"""JinSB 1.0.13 native hook runtime embedded as JinSBNative.framework.

The runtime is opt-in, built separately from Samae's Terminus core, and
mutually exclusive with Samae's own SpringBoard routes.
"""
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = ROOT / "Sources"
NATIVE = SRC / "Access/JinSBNative"
ok = True


def check(condition, message):
    global ok
    print(("ok   " if condition else "FAIL "), message)
    ok = ok and condition


def text(path):
    return pathlib.Path(path).read_text(errors="ignore")


project = text(ROOT / "project.yml")
facade_h = text(NATIVE / "SamaeJinSBNative.h")
facade_m = text(NATIVE / "SamaeJinSBNative.m")
notice = text(NATIVE / "NOTICE-JinSB.txt")
notices = text(ROOT / "THIRD_PARTY_NOTICES.md")
readme = text(ROOT / "README.md")
about = text(SRC / "App/AboutView.swift")
access = text(SRC / "Access/Terminus/SamaeTerminusAccess.swift")
model = text(SRC / "App/AppModel.swift")
tool = text(SRC / "App/JinSBNativeTool.swift")
tools = text(SRC / "App/ToolsView.swift")
settings_view = text(SRC / "App/SettingsView.swift")
build = text(ROOT / "scripts/build-ipa.sh")
delegate = text(SRC / "App/SamaeAppDelegate.swift")
bridge = text(SRC / "Access/CardFace-Bridging-Header.h")
doc = text(ROOT / "docs/jinsb-review.md")


# Framework target and separation from Samae's own Terminus tree.
check("  JinSBNative:\n    type: framework" in project
      and "- target: JinSBNative\n        embed: true" in project
      and "Access/JinSBNative/**" in project
      and "JinSBNative: all" in project,
      "project.yml builds and embeds JinSBNative and excludes it from the app target")
check('      - path: Sources/Access/JinSBNative/jinsb/Tweaks\n        buildPhase: sources\n        excludes:\n          - "**/LICENSE"' in project
      and "buildPhase: resources" in project,
      "tweak assembly is compiled and the Atria licence is bundled as a resource")
for name in ("Inject.m", "Pump.m", "Hook.m", "Bridge.m", "TweakRT.m", "RLTweak.h",
             "Kernel.m", "Sources.m", "Prefs.m", "ViewController.m", "Respring.m"):
    check((NATIVE / "jinsb" / name).is_file(), "embedded runtime file exists: " + name)
check((NATIVE / "jinsb/Tweaks/MilkyWay").is_dir()
      and (NATIVE / "jinsb/Tweaks/Atria").is_dir()
      and (NATIVE / "jinsb/Tweaks/DuoMirror").is_dir()
      and (NATIVE / "jinsb/Tweaks/NetHUD").is_dir()
      and (NATIVE / "jinsb/Tweaks/Cylinder").is_dir(),
      "MilkyWay, Atria, DuoMirror, NetHUD and Cylinder tweaks are bundled")
check(not (SRC / "Access/Terminus/Inject.m").exists()
      and not (SRC / "Access/Terminus/Hook.m").exists()
      and not (SRC / "Access/Terminus/Pump.m").exists(),
      "JinSB's runtime is not merged into Samae's Terminus core")


# Framework-safe admission and resources.
check("const struct mach_header_64 *jinsbOwnHeader(void);" in text(NATIVE / "jinsb/JinSBFramework.h")
      and "NSBundle *jinsbResourceBundle(void);" in text(NATIVE / "jinsb/JinSBFramework.h"),
      "the embedded framework resolves its own Mach-O header and bundle")
for name in ("Bridge.m", "TweakRT.m", "Inject.m"):
    source = text(NATIVE / "jinsb" / name)
    check("jinsbOwnHeader()" in source and "_mh_execute_header" not in source,
          name + " reads sections from the framework header")
for name in ("Sources.m", "Respring.m", "Cylinder/cylinder_recorder.m"):
    source = text(NATIVE / "jinsb" / name)
    check("jinsbResourceBundle()" in source and "NSBundle.mainBundle" not in source,
          name + " loads its resources from the framework bundle")
check('#define JINSB_RUNTIME_VERSION @"1.0.13"' in text(NATIVE / "jinsb/JinSBFramework.h")
      and "JINSB_RUNTIME_VERSION" in text(NATIVE / "jinsb/ViewController.m")
      and "NSBundle.mainBundle" not in text(NATIVE / "jinsb/ViewController.m"),
      "the embedded runtime logs the 1.0.13 tag rather than Samae's bundle version")
for name in ("terminus/krw/krw.m", "terminus/krw/krw_ext.m"):
    source = text(NATIVE / "jinsb" / name)
    check("jinsbResourceBundle() pathForResource" in source
          and 'NSBundle.mainBundle pathForResource' not in source
          and 'NSBundle.mainBundle URLForResource' not in source,
          name + " looks for kernelcaches and templates in the framework bundle")
assembly = list((NATIVE / "jinsb/Tweaks").rglob("*.s"))
check(len(assembly) > 20
      and all('CydiaSubstrate' not in text(p) for p in assembly),
      "generated tweak assembly no longer links the unavailable CydiaSubstrate")
overlap_names = ("KRWContext", "KRWTransport", "KRWModelLoadResult",
                 "KRWModelUnloadTicket", "Partial", "PartialOrderedMutableDictionary")
runtime_sources = list((NATIVE / "jinsb").rglob("*.h")) + \
    list((NATIVE / "jinsb").rglob("*.m"))
runtime_text = "\n".join(text(p) for p in runtime_sources)
import re
check(all(not re.search(r"\b" + re.escape(name) + r"\b", runtime_text)
          for name in overlap_names)
      and "JinSBKRWContext" in runtime_text
      and "JinSBKRWTransport" in runtime_text
      and "JinSBPartialOrderedMutableDictionary" in runtime_text
      and "NSValue (JinSBZipCentralDirectoryFileHeader)" in runtime_text,
      "JinSB's duplicate Objective-C classes and NSValue category are renamed")


# Objective-C facade and Swift bridge.
for symbol in ("SamaeJinSBNativeCreateViewController", "SamaeJinSBNativeRuntimeReady",
               "SamaeJinSBNativePrepare", "SamaeJinSBNativeApplicationWillTerminate"):
    check(symbol + "(" in facade_h and symbol in facade_m,
          "facade exports " + symbol)
check("rl_hooks_remove_all()" in facade_m and "prefs_keep_copy()" in facade_m,
      "the facade loads settings and removes hooks on termination")
check("signal(SIGTERM, SIG_IGN)" in facade_m
      and "static dispatch_source_t term;" in facade_m
      and "DISPATCH_SOURCE_TYPE_SIGNAL" in facade_m
      and "if (g_rl_ready) rl_hooks_remove_all();" in facade_m
      and "SamaeJinSBNativeInstallTerminationWatch()" in facade_m,
      "the facade installs JinSB's SIGTERM hook cleanup before injection")
check("#import \"JinSBNative/SamaeJinSBNative.h\"" in bridge,
      "Swift sees the facade through the bridging header")
check("SamaeJinSBNativeApplicationWillTerminate()" in delegate
      and delegate.index("SamaeJinSBNativeApplicationWillTerminate()")
      < delegate.index("SamaeTerminusLifecycle.shared.applicationWillTerminate()"),
      "app termination removes JinSB's hooks before Samae's own cleanup")
check(facade_m.count("prefs_keep_copy()") == 1
      and "static void SamaeJinSBNativeLoadOnce(void)" in facade_m
      and "SamaeJinSBNativeLoadOnce();" in facade_m,
      "settings are loaded and the SIGTERM watch installed exactly once")


# Mutual exclusion with Samae's Terminus engine.
check("private static var nativeHookMode = false" in access
      and "return active && !nativeHookMode" in access
      and "return !nativeHookMode && !hasFailed" in access
      and "if nativeHookMode" in access
      and "static func setNativeHookMode" in access,
      "Samae's Terminus route, access and isActive are disabled in native mode")
check("SamaeTerminusAccess.setNativeHookMode(true)" in model
      and "SamaeTerminusLiveMode.shared.stop()" in model
      and "SamaeTerminusReleaseKernelSession()" in model
      and "SamaeJinSBNativePrepare()" in model,
      "entering native mode releases Samae's Terminus sessions first")
check("!isJinSBNativeMode && SamaeTerminusAccess.shouldUseTerminus" in model
      and "guard isJinSBNativeMode, !SamaeJinSBNativeRuntimeReady() else { return }" in model
      and "SamaeTerminusAccess.setNativeHookMode(false)" in model,
      "Terminus stays off after injection and re-enables only before injection")


# Opt-in UI and warnings.
check('title: L("JinSB Native Runtime")' in tools and "AnyView(JinSBNativeTool())" in tools,
      "Tools lists the JinSB Native Runtime entry")
check("Start Native Hook Runtime" in tool
      and "Start JinSB native mode?" in tool
      and "JinSB cannot remove its SpringBoard hook channel without ending this process" in tool
      and "Stop Samae from the app switcher" in tool
      and "can freeze or restart SpringBoard" in tool
      and "arm64e" in tool and "iOS 27.0–27.2.1" in tool,
      "the native screen is opt-in and warns about process scope, risk and requirements")
check("await model.enterJinSBNativeMode()" in tool
      and "model.leaveJinSBNativeModeIfIdle()" in tool
      and "SamaeJinSBNativeCreateViewController()" in tool,
      "the UI releases Terminus before presenting JinSB and checks for an early close")
check("if !model.isJinSBNativeMode && SamaeTerminusAccess.isSupported" in settings_view
      and ".disabled(model.isJinSBNativeMode)" in settings_view
      and "JinSB native mode owns this run" in settings_view,
      "Settings hides Run Terminus and explains the route while native mode owns the run")


# Signing, licensing and release metadata.
check('codesign -f -s - "$APP/Frameworks/JinSBNative.framework"' in build,
      "the IPA pipeline signs the embedded JinSB framework")
check("Tag: 1.0.13" in notice and "6a774cb" in notice
      and "confirmed permission from the author" in notice
      and "is not a claim that those parts are GPL" in notice
      and "Atria: GPL-3.0" in notice
      and "prefixed" in notice and "SIGTERM" in notice,
      "the embedded runtime notice records provenance, permission and licences")
check("GNU GENERAL PUBLIC LICENSE" in text(NATIVE / "jinsb/Tweaks/Atria/LICENSE"),
      "Atria's GPL-3.0 licence is preserved")
check("author's permission" in notices and "no explicit licence" in notices
      and "JinSBNative.framework" in notices and "Atria is **GPL-3.0**" in notices,
      "third-party notices describe the native runtime and its permission")
check("34306 — jinsb" in readme and "author's permission" in readme
      and "JinSB native runtime & tweaks" in about,
      "README and in-app credits include the native runtime")
check("JinSBNative.framework" in doc and "mutually exclusive" in doc
      and "no explicit licence" in doc,
      "the JinSB audit documents the 3.8.6 native integration")
changelog = json.loads(text(SRC / "Resources/changelog.json"))
latest = changelog["versions"][0]
check(latest["version"] == "3.8.6"
      and "JinSB Native Runtime" in json.dumps(latest, ensure_ascii=False)
      and latest["items"],
      "in-app release notes list 3.8.6 native runtime")
check("# Samae 3.8.6" in latest["notes"] and "3.8.6 (31)" in latest["notes"],
      "3.8.6 notes carry the build number")
check("## 3.8.6" in text(ROOT / "CHANGELOG.md")
      and "source-3.8.6-blue" in readme
      and 'MARKETING_VERSION: "3.8.6"' in project
      and 'CURRENT_PROJECT_VERSION: "31"' in project,
      "source version is 3.8.6 (31)")

raise SystemExit(0 if ok else 1)
