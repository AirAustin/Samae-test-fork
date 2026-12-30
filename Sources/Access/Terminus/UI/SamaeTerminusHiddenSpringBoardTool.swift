// SPDX-License-Identifier: GPL-3.0-only
//
//  SamaeTerminusHiddenSpringBoardTool.swift
//  SpringBoard hidden plist browser and quick toggles exposed once
//  Terminus has activated system file access.
//

import SwiftUI

private struct SamaeTerminusHiddenSpringBoardToggle: Identifiable {
    let id: String
    let title: String
    let detail: String
    let key: String
    let path: String
}

private final class SamaeTerminusHiddenSpringBoardModel: ObservableObject {
    @Published var values: [String: Bool] = [:]
    @Published var status = ""
    @Published var busy = false

    let toggles: [SamaeTerminusHiddenSpringBoardToggle] = [
        SamaeTerminusHiddenSpringBoardToggle(
            id: "touches", title: "Show Touches",
            detail: "Draws a dot wherever you touch the screen.",
            key: "BKDigitizerVisualizeTouches",
            path: "/var/mobile/Library/Preferences/com.apple.backboardd.plist"),
        SamaeTerminusHiddenSpringBoardToggle(
            id: "build", title: "Show Build Version",
            detail: "Shows the iOS build number in the status bar.",
            key: "UIStatusBarShowBuildVersion",
            path: "/var/mobile/Library/Preferences/.GlobalPreferences.plist"),
        SamaeTerminusHiddenSpringBoardToggle(
            id: "metalhud", title: "Metal HUD in All Apps",
            detail: "Shows the Metal frame-rate overlay in Metal apps.",
            key: "MetalForceHudEnabled",
            path: "/var/mobile/Library/Preferences/.GlobalPreferences.plist"),
        SamaeTerminusHiddenSpringBoardToggle(
            id: "lowbatt", title: "Disable Low Battery Alerts",
            detail: "No more 20% / 10% battery pop-ups.",
            key: "SBHideLowPowerAlerts",
            path: "/var/mobile/Library/Preferences/com.apple.springboard.plist"),
        SamaeTerminusHiddenSpringBoardToggle(
            id: "breadcrumbs", title: "Disable Breadcrumbs",
            detail: "No back-to-app chip in the status bar.",
            key: "SBNeverBreadcrumb",
            path: "/var/mobile/Library/Preferences/com.apple.springboard.plist"),
        SamaeTerminusHiddenSpringBoardToggle(
            id: "lockafterrespring", title: "Disable Lock After Respring",
            detail: "The device stays unlocked after SpringBoard restarts.",
            key: "SBDontLockAfterCrash",
            path: "/var/mobile/Library/Preferences/com.apple.springboard.plist"),
        SamaeTerminusHiddenSpringBoardToggle(
            id: "pastesound", title: "Play Sound on Paste",
            detail: "Plays a sound whenever an app reads the clipboard.",
            key: "PlaySoundOnPaste",
            path: "/var/mobile/Library/Preferences/com.apple.Pasteboard.plist"),
        SamaeTerminusHiddenSpringBoardToggle(
            id: "pastenotify", title: "System Paste Notifications",
            detail: "Shows a banner whenever an app pastes.",
            key: "AnnounceAllPastes",
            path: "/var/mobile/Library/Preferences/com.apple.Pasteboard.plist"),
        SamaeTerminusHiddenSpringBoardToggle(
            id: "appstoredbg", title: "App Store Debug Gesture",
            detail: "Enables the App Store's hidden debug gesture.",
            key: "debugGestureEnabled",
            path: "/var/mobile/Library/Preferences/com.apple.AppStore.plist"),
        SamaeTerminusHiddenSpringBoardToggle(
            id: "notesdbg", title: "Notes Debug Mode",
            detail: "Enables Notes' debug mode.",
            key: "DebugModeEnabled",
            path: "/var/mobile/Library/Preferences/com.apple.mobilenotes.plist"),
        SamaeTerminusHiddenSpringBoardToggle(
            id: "reducemotion", title: "Reduce Motion",
            detail: "Minimize UI motion and animations.",
            key: "ReduceMotionEnabled",
            path: "/var/mobile/Library/Preferences/com.apple.Accessibility.plist"),
    ]

    private let managedRoot = "/var/Managed Preferences/mobile"

    func load() {
        var next: [String: Bool] = [:]
        for toggle in toggles {
            next[toggle.id] = readValue(toggle) ?? false
        }
        values = next
    }

    private func readValue(_ toggle: SamaeTerminusHiddenSpringBoardToggle) -> Bool? {
        // The source of truth is cfprefsd, not the file on disk: it caches the
        // domain and may rewrite the plist in its own form, so parsing the file
        // shows a stale value even after the setting took effect. Ask
        // CFPreferences first, then fall back to reading the files.
        let name = (toggle.path as NSString).lastPathComponent
        let domain = name.hasSuffix(".plist") ? String(name.dropLast(6)) : name
        let appID: CFString = (domain == ".GlobalPreferences")
            ? kCFPreferencesAnyApplication : domain as CFString
        for user in [kCFPreferencesCurrentUser, kCFPreferencesAnyUser] {
            if let value = CFPreferencesCopyValue(toggle.key as CFString, appID, user, kCFPreferencesAnyHost) {
                if let bool = value as? Bool { return bool }
                if let number = value as? NSNumber { return number.boolValue }
            }
        }
        let direct = ([toggle.path, managedRoot + "/" + name]
            .compactMap { try? Data(contentsOf: URL(fileURLWithPath: $0)) }
            .first { !$0.isEmpty })
        guard let data = direct,
              let obj = try? PropertyListSerialization.propertyList(
                from: data, options: [], format: nil),
              let dict = obj as? [String: Any],
              let value = dict[toggle.key] else { return nil }
        if let bool = value as? Bool { return bool }
        if let number = value as? NSNumber { return number.boolValue }
        return nil
    }

    func set(_ toggle: SamaeTerminusHiddenSpringBoardToggle, on: Bool) {
        guard !busy else { return }
        busy = true
        status = String(format: L("Writing %@…"), L(toggle.title))
        let snapshot = values
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let result = self.write(toggle, on: on)
            DispatchQueue.main.async {
                self.busy = false
                if result.ok {
                    self.values[toggle.id] = on
                    self.status = String(format: L("%@: %@. Refresh SpringBoard to apply."),
                                         L(toggle.title), on ? L("enabled") : L("removed"))
                } else {
                    self.values = snapshot
                    self.status = String(format: L("%@ failed: %@"), L(toggle.title), result.message)
                }
            }
        }
    }

    private func write(_ toggle: SamaeTerminusHiddenSpringBoardToggle,
                       on: Bool) -> ToolOperationResult {
        let candidates = [toggle.path,
                          managedRoot + "/" + (toggle.path as NSString).lastPathComponent,
                          "/private" + toggle.path]
        let existing = candidates.first(where: {
            FileManager.default.fileExists(atPath: $0)
        })
        // When the preference file does not exist yet, create it in the
        // writable mobile preference domain. Managed Preferences is root-owned
        // and cannot be created without root, so it is only used when it is
        // already present.
        let target = existing ?? toggle.path
        guard SamaeTerminusAccess.ensureAccess() else {
            let reason = SamaeTerminusAccess.statusText
            return ToolOperationResult(ok: false,
                message: reason.isEmpty ? "Terminus is not active." : reason)
        }
        var dict: [String: Any] = [:]
        if let existing,
           let data = SamaeTerminusFileBackend.shared.readFile(at: existing), !data.isEmpty {
            guard let obj = try? PropertyListSerialization.propertyList(
                    from: data, options: [], format: nil),
                  let parsed = obj as? [String: Any] else {
                return ToolOperationResult(ok: false,
                    message: String(format: L("%@ is not a dictionary plist"), existing))
            }
            dict = parsed
        }
        if on {
            dict[toggle.key] = true
        } else {
            if dict[toggle.key] == nil {
                return ToolOperationResult(ok: true,
                    message: String(format: L("%@ is already at its default."), toggle.key))
            }
            dict.removeValue(forKey: toggle.key)
        }
        guard let output = try? PropertyListSerialization.data(
            fromPropertyList: dict, format: .binary, options: 0),
            // Never hand a daemon a plist we cannot read back: a malformed
            // com.apple.springboard or .GlobalPreferences file is exactly what
            // keeps SpringBoard from launching (the white-Apple boot loop).
            (try? PropertyListSerialization.propertyList(
                from: output, options: [], format: nil)) is [String: Any] else {
            return ToolOperationResult(ok: false,
                message: String(format: L("could not encode %@"), toggle.key))
        }
        return SamaeTerminusFileBackend.createOrWrite(output, to: target)
    }
}

struct SamaeTerminusHiddenSpringBoardTool: View {
    @StateObject private var model = SamaeTerminusHiddenSpringBoardModel()
    @EnvironmentObject private var app: AppModel

    var body: some View {
            List {
                Section {
                    Button {
                        model.load()
                    } label: {
                        Label(L("Refresh Values"), systemImage: "arrow.clockwise")
                    }
                    .disabled(model.busy)
                    if model.busy {
                        ProgressView()
                    }
                    if !model.status.isEmpty {
                        Text(model.status)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text(L("Hidden Preference Toggles"))
                }

                Section {
                    ForEach(model.toggles) { toggle in
                        Toggle(isOn: Binding(
                            get: { model.values[toggle.id] ?? false },
                            set: { model.set(toggle, on: $0) }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L(toggle.title))
                                Text(L(toggle.detail))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .disabled(model.busy || !app.isTerminusUser)
                    }
                } header: {
                    Text(L("SpringBoard & System Switches"))
                } footer: {
                    Text(L("Off removes the key so iOS returns to its default. Most switches need Refresh SpringBoard or a daemon restart to take effect."))
                }
            }
        .navigationTitle(L("Hidden SpringBoard Settings"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.load() }
    }
}
