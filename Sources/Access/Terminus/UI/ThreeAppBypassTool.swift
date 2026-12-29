// SPDX-License-Identifier: GPL-3.0-only
//
//  ThreeAppBypassTool.swift
//  Samae
//
//  Terminus's 3 App Bypass: remove installd's free-profile marker from sideloaded
//  app bundles. Terminus file access covers the bundle locations; if a bundle
//  is not owned by the current user, the Terminus APFS ownership fallback
//  makes it writable first.

import SwiftUI
import Darwin

private let freeProfileMarker = "com.apple.installd.validatedByFreeProfile"

struct ThreeAppBypassApp: Identifiable {
    let id: String
    let name: String
    let bundleID: String
    let path: String
    let bypassed: Bool
}

private func sideloadMarkerAbsent(_ path: String) -> Bool {
    errno = 0
    let size = path.withCString {
        getxattr($0, freeProfileMarker, nil, 0, 0, 0)
    }
    return size < 0 && errno == ENOATTR
}

private func scanSideloadedApps() -> [ThreeAppBypassApp] {
    let fm = FileManager.default
    let roots = [
        "/private/var/containers/Bundle/Application",
        "/var/containers/Bundle/Application",
    ]
    var seen = Set<String>()
    var apps: [ThreeAppBypassApp] = []
    for root in roots {
        guard let containers = try? fm.contentsOfDirectory(atPath: root) else { continue }
        for container in containers {
            let directory = root + "/" + container
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: directory, isDirectory: &isDirectory),
                  isDirectory.boolValue,
                  let entries = try? fm.contentsOfDirectory(atPath: directory) else { continue }
            for entry in entries where entry.hasSuffix(".app") {
                let bundle = directory + "/" + entry
                let normalized = bundle.hasPrefix("/private/")
                    ? String(bundle.dropFirst(8)) : bundle
                if seen.contains(normalized) { continue }
                // Only free-provisioned apps carry this marker; App Store apps
                // and system apps are not part of the 3-app limit.
                guard fm.fileExists(atPath: bundle + "/embedded.mobileprovision") else { continue }
                let info = NSDictionary(contentsOfFile: bundle + "/Info.plist") as? [String: Any]
                let name = (info?["CFBundleDisplayName"] as? String)
                    ?? (info?["CFBundleName"] as? String)
                    ?? entry
                let bundleID = (info?["CFBundleIdentifier"] as? String) ?? "unknown"
                seen.insert(normalized)
                apps.append(ThreeAppBypassApp(
                    id: bundle,
                    name: name,
                    bundleID: bundleID,
                    path: bundle,
                    bypassed: sideloadMarkerAbsent(bundle)))
            }
        }
    }
    return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
}

private func bypassSideloadedApps(_ paths: [String]) -> (Int, [String]) {
    guard SamaeTerminusAccess.ensureAccess() else {
        let reason = SamaeTerminusAccess.statusText
        return (0, [reason.isEmpty ? "Terminus is not active." : reason])
    }
    var changed = 0
    var failures: [String] = []
    for path in paths {
        if sideloadMarkerAbsent(path) {
            changed += 1
            continue
        }
        let name = URL(fileURLWithPath: path).lastPathComponent
        errno = 0
        if path.withCString({ removexattr($0, freeProfileMarker, 0) }) == 0 {
            changed += 1
            continue
        }
        let code = errno
        if code == ENOATTR {
            changed += 1
            continue
        }
        if code == EPERM || code == EACCES {
            var ownerError: NSString?
            if SamaeTerminusSetFileOwner(path, 501, 501, &ownerError) {
                errno = 0
                if path.withCString({ removexattr($0, freeProfileMarker, 0) }) == 0 {
                    changed += 1
                    continue
                }
                let retryCode = errno
                if retryCode == ENOATTR {
                    changed += 1
                    continue
                }
                failures.append("\(name): \(String(cString: strerror(retryCode)))")
            } else {
                let detail = (ownerError as String?) ?? "ownership change failed"
                failures.append("\(name): \(detail)")
            }
        } else {
            failures.append("\(name): \(String(cString: strerror(code)))")
        }
    }
    return (changed, failures)
}

@MainActor
final class ThreeAppBypassModel: ObservableObject {
    @Published var apps: [ThreeAppBypassApp] = []
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var loaded = false
    @Published var alertMessage: String?

    var pendingCount: Int { apps.filter { !$0.bypassed }.count }

    func load() async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Scanning sideloaded apps…")
        let outcome = await Task.detached(priority: .userInitiated) { () -> (apps: [ThreeAppBypassApp], error: String?) in
            guard SamaeTerminusAccess.ensureAccess() else {
                let detail = SamaeTerminusAccess.statusText
                return ([], detail.isEmpty ? "Terminus is not active." : detail)
            }
            return (scanSideloadedApps(), nil)
        }.value
        apps = outcome.apps
        loaded = true
        busy = false
        if let error = outcome.error { alertMessage = error }
    }

    func bypassAll() async {
        guard !busy else { return }
        let paths = apps.filter { !$0.bypassed }.map(\.path)
        guard !paths.isEmpty else {
            alertMessage = L("All sideloaded apps are already bypassed.")
            return
        }
        busy = true
        busyTitle = L("Bypassing the 3 app limit…")
        let outcome = await Task.detached(priority: .userInitiated) {
            bypassSideloadedApps(paths)
        }.value
        busy = false
        var message: String
        if outcome.0 > 0 {
            message = String(format: L("Bypassed %d app(s)."), outcome.0)
        } else {
            message = L("No apps were changed.")
        }
        if !outcome.1.isEmpty {
            message += "\n\n" + outcome.1.prefix(6).joined(separator: "\n")
            if outcome.1.count > 6 {
                message += "\n" + String(format: L("…and %d more."), outcome.1.count - 6)
            }
        }
        alertMessage = message
        await load()
    }
}

struct ThreeAppBypassTool: View {
    @EnvironmentObject private var app: AppModel
    @AppStorage(AppThemeStore.key) private var themeID = "default"
    @StateObject private var model = ThreeAppBypassModel()

    var body: some View {
        List {
            Section {
                SamaeTabHero(icon: "app.badge.checkmark", tint: .green,
                             title: L("3 App Bypass"),
                             detail: L("Remove installd's free-profile limit marker"))
            }
            .samaeBannerRow()

            if !app.isTerminusUser {
                Section {
                    Label(L("This tool is available only while Terminus access is active."),
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }

            Section {
                if model.apps.isEmpty {
                    if model.loaded {
                        Text(L("No sideloaded apps found."))
                            .foregroundStyle(.secondary)
                    } else {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(L("Scanning sideloaded apps…"))
                        }
                    }
                } else {
                    ForEach(model.apps) { item in
                        HStack(spacing: 12) {
                            AppIconView(bundleID: item.bundleID, name: item.name, size: 42)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(.headline)
                                Text(item.bundleID)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            if item.bypassed {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                    .accessibilityLabel(L("Bypassed"))
                            }
                        }
                    }
                }
            } header: {
                Text(L("Sideloaded Apps"))
            } footer: {
                Text(L("Needs to be reapplied every time you sideload a new app."))
            }
            .themedCard()

            Section {
                Button {
                    Task { await model.bypassAll() }
                } label: {
                    Label(L("Bypass 3 App Limit"), systemImage: "app.badge.checkmark")
                }
                .disabled(model.busy || model.pendingCount == 0)
            } footer: {
                Text(L("Removes the free-profile marker from apps with an embedded mobileprovision. Requires Terminus access."))
            }
            .themedCard()
        }
        .navigationTitle(L("3 App Bypass"))
        .navigationBarTitleDisplayMode(.inline)
        .themedScreenBackground(themeID)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await model.load() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(model.busy)
            }
        }
        .task { if !model.loaded { await model.load() } }
        .overlay {
            if model.busy { BusyOverlay(title: model.busyTitle, log: []) }
        }
        .animation(.easeInOut(duration: 0.18), value: model.busy)
        .alert(Brand.name, isPresented: Binding(
            get: { model.alertMessage != nil },
            set: { if !$0 { model.alertMessage = nil } }
        )) {
            Button(L("OK")) { model.alertMessage = nil }
        } message: {
            Text(model.alertMessage ?? "")
        }
    }
}
