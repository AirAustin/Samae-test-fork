// SPDX-License-Identifier: GPL-3.0-only
//
//  SamaeTerminusTweakSourcesModel.swift
//  Samae
//
//  Sources, downloads and the install queue for third-party tweak repositories.

import SwiftUI

struct SamaeTerminusRepoPackage: Identifiable, Hashable {
    let sourceURL: String
    let repoName: String
    let repoAuthor: String
    let tweakID: String
    let name: String
    let detail: String
    let version: String
    let author: String
    let symbol: String
    let scriptURL: String
    let installed: Bool
    let installedVersion: String
    let unsupportedReason: String
    let compatibilityNote: String

    var id: String { sourceURL + "\n" + tweakID }
    var hasUpdate: Bool {
        installed && !version.isEmpty && installedVersion != version
    }
    var installDisabled: Bool { !unsupportedReason.isEmpty }
}

enum SamaeTerminusRepoIntent: String, Codable {
    case install
    case uninstall
}

struct SamaeTerminusRepoPending: Identifiable, Codable, Hashable {
    let sourceURL: String
    let tweakID: String
    let name: String
    let scriptURL: String
    let version: String
    let intent: SamaeTerminusRepoIntent

    var id: String { sourceURL + "\n" + tweakID }
}

@MainActor
final class SamaeTerminusTweakSourcesModel: ObservableObject {
    static let shared = SamaeTerminusTweakSourcesModel()
    private let queueKey = "SamaeTerminusRepoQueue"

    @Published var sources: [String] = []
    @Published var packages: [SamaeTerminusRepoPackage] = []
    @Published var pending: [SamaeTerminusRepoPending] = []
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var message = ""
    @Published var alertMessage: String?

    private init() {
        loadPending()
        reload()
    }

    func reload() {
        sources = SamaeTerminusRepoSources()
        let raw = SamaeTerminusRepoPackages()
        packages = raw.compactMap { dict -> SamaeTerminusRepoPackage? in
            guard let sourceURL = dict["sourceURL"] as? String,
                  let tweakID = dict["id"] as? String else { return nil }
            return SamaeTerminusRepoPackage(
                sourceURL: sourceURL,
                repoName: (dict["repoName"] as? String) ?? sourceURL,
                repoAuthor: (dict["repoAuthor"] as? String) ?? "",
                tweakID: tweakID,
                name: (dict["name"] as? String) ?? tweakID,
                detail: (dict["detail"] as? String) ?? "",
                version: (dict["version"] as? String) ?? "",
                author: (dict["author"] as? String) ?? "",
                symbol: (dict["symbol"] as? String) ?? "puzzlepiece.extension",
                scriptURL: (dict["scriptURL"] as? String) ?? "",
                installed: (dict["installed"] as? Bool) ?? false,
                installedVersion: (dict["installedVersion"] as? String) ?? "",
                unsupportedReason: (dict["unsupportedReason"] as? String) ?? "",
                compatibilityNote: (dict["compatibilityNote"] as? String) ?? "")
        }
        if !pending.isEmpty {
            let known = Set(packages.map(\.id))
            pending.removeAll { !known.contains($0.id) }
            savePending()
        }
    }

    var installedCount: Int { packages.filter(\.installed).count }

    func packages(for source: String) -> [SamaeTerminusRepoPackage] {
        packages.filter { $0.sourceURL == source }
    }

    func queueIntent(for package: SamaeTerminusRepoPackage) -> SamaeTerminusRepoIntent? {
        pending.first { $0.id == package.id }?.intent
    }

    func toggleQueue(_ package: SamaeTerminusRepoPackage) {
        if let existing = pending.first(where: { $0.id == package.id }) {
            pending.removeAll { $0.id == existing.id }
            savePending()
            return
        }
        let intent: SamaeTerminusRepoIntent =
            package.installed && !package.hasUpdate ? .uninstall : .install
        guard !(intent == .install && package.installDisabled) else { return }
        pending.append(SamaeTerminusRepoPending(
            sourceURL: package.sourceURL, tweakID: package.tweakID,
            name: package.name, scriptURL: package.scriptURL,
            version: package.version, intent: intent))
        savePending()
    }

    func queueUninstall(_ package: SamaeTerminusRepoPackage) {
        pending.removeAll { $0.id == package.id }
        pending.append(SamaeTerminusRepoPending(
            sourceURL: package.sourceURL, tweakID: package.tweakID,
            name: package.name, scriptURL: package.scriptURL,
            version: package.version, intent: .uninstall))
        savePending()
    }

    func queueInstall(_ package: SamaeTerminusRepoPackage) {
        guard !package.installDisabled else { return }
        pending.removeAll { $0.id == package.id }
        pending.append(SamaeTerminusRepoPending(
            sourceURL: package.sourceURL, tweakID: package.tweakID,
            name: package.name, scriptURL: package.scriptURL,
            version: package.version, intent: .install))
        savePending()
    }

    func clearQueue() {
        pending.removeAll()
        savePending()
    }

    func removePending(_ item: SamaeTerminusRepoPending) {
        pending.removeAll { $0.id == item.id }
        savePending()
    }

    func addSource(_ url: String) async -> Bool {
        guard let valid = validatedHTTPSURL(url) else {
            alertMessage = L("Enter a valid HTTPS source URL.")
            return false
        }
        guard !busy else { return false }
        busy = true
        busyTitle = L("Loading source…")
        let result = await Task.detached(priority: .userInitiated) { () -> (Bool, String) in
            var error: NSString?
            let ok = SamaeTerminusRepoAddSource(valid, &error)
            return (ok, (error as String?) ?? "")
        }.value
        busy = false
        if result.0 {
            reload()
            message = L("Source added. Its package list is now available.")
            return true
        }
        alertMessage = result.1.isEmpty ? L("The source could not be loaded.") : result.1
        return false
    }

    func refreshSource(_ source: String) async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Refreshing source…")
        let result = await Task.detached(priority: .userInitiated) { () -> (Bool, String) in
            var error: NSString?
            let ok = SamaeTerminusRepoRefreshSource(source, &error)
            return (ok, (error as String?) ?? "")
        }.value
        busy = false
        if result.0 {
            reload()
            message = L("Source refreshed.")
        } else {
            alertMessage = result.1.isEmpty ? L("The source could not be refreshed.") : result.1
        }
    }

    func refreshAll() async {
        guard !busy, !sources.isEmpty else { return }
        busy = true
        busyTitle = L("Refreshing sources…")
        let urls = sources
        let failures = await Task.detached(priority: .userInitiated) { () -> [String] in
            var failed: [String] = []
            for url in urls {
                var error: NSString?
                if !SamaeTerminusRepoRefreshSource(url, &error) {
                    failed.append(url)
                }
            }
            return failed
        }.value
        busy = false
        reload()
        if failures.isEmpty {
            message = L("All sources were refreshed.")
        } else {
            alertMessage = String(format: L("%d source(s) could not be refreshed."), failures.count)
        }
    }

    func removeSource(_ source: String) {
        guard !SamaeTerminusLiveTweaksActive() else {
            alertMessage = L("Stop Live Tweaks before removing a source.")
            return
        }
        SamaeTerminusRepoRemoveSource(source)
        pending.removeAll { $0.sourceURL == source }
        savePending()
        reload()
    }

    /// Applies only the supplied pending items. Successful rows leave the
    /// queue; failed rows stay so a retry can download them again.
    func apply(_ items: [SamaeTerminusRepoPending]) async {
        guard !busy, !items.isEmpty else { return }
        guard !SamaeTerminusLiveTweaksActive() else {
            alertMessage = L("Stop Live Tweaks before installing or removing downloaded tweaks.")
            return
        }
        busy = true
        busyTitle = L("Applying changes…")
        let result = await Task.detached(priority: .userInitiated) { () -> (Set<String>, [String]) in
            var succeeded = Set<String>()
            var failures: [String] = []
            for item in items {
                var error: NSString?
                let ok: Bool
                if item.intent == .install {
                    ok = SamaeTerminusRepoInstallTweak(item.sourceURL, item.tweakID,
                                                       item.scriptURL, item.version, &error)
                } else {
                    ok = SamaeTerminusRepoUninstallTweak(item.sourceURL, item.tweakID)
                }
                if ok {
                    succeeded.insert(item.id)
                } else {
                    let reason = (error as String?) ?? L("download or install failed")
                    failures.append("\(item.name): \(reason)")
                }
            }
            return (succeeded, failures)
        }.value
        pending.removeAll { result.0.contains($0.id) }
        savePending()
        busy = false
        reload()
        if result.1.isEmpty {
            message = installedCount > 0
                ? L("Changes applied. Start Live Tweaks and enable downloaded tweaks to run them.")
                : L("Changes applied.")
        } else {
            alertMessage = result.1.joined(separator: "\n")
        }
    }

    func applyAll() async {
        await apply(pending)
    }

    private func validatedHTTPSURL(_ text: String) -> String? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: value),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty else { return nil }
        return value
    }

    private func savePending() {
        if let data = try? JSONEncoder().encode(pending) {
            UserDefaults.standard.set(data, forKey: queueKey)
        }
    }

    private func loadPending() {
        guard let data = UserDefaults.standard.data(forKey: queueKey),
              let items = try? JSONDecoder().decode([SamaeTerminusRepoPending].self, from: data)
        else { return }
        pending = items
    }
}
