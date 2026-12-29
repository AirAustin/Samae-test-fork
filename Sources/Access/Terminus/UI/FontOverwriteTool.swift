// SPDX-License-Identifier: GPL-3.0-only
//
//  FontOverwriteTool.swift
//  Samae
//
//  Terminus's Font Overwrite feature. The system font file is backed up, then
//  written through a vnode-backed mapping with Terminus kernel read/write.
//  This bypasses the read-only system volume without replacing the file or
//  changing its permissions.

import SwiftUI
import CoreText
import UniformTypeIdentifiers
import Foundation

enum FontOverwriteTarget: String, CaseIterable, Identifiable {
    case standard
    case italic
    case monospace
    case emoji

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return L("Standard")
        case .italic: return L("Italic")
        case .monospace: return L("Monospace")
        case .emoji: return L("Emoji")
        }
    }

    var path: String {
        switch self {
        case .standard: return "/System/Library/Fonts/Core/SFUI.ttf"
        case .italic: return "/System/Library/Fonts/Core/SFUIItalic.ttf"
        case .monospace: return "/System/Library/Fonts/Core/SFUIMono.ttf"
        case .emoji: return "/System/Library/Fonts/CoreAddition/AppleColorEmoji-160px.ttc"
        }
    }

    var filename: String { (path as NSString).lastPathComponent }
    var requiresTTC: Bool { self == .emoji }
}

struct ImportedFont: Identifiable {
    var id: String { url.path }
    let name: String
    let url: URL
}

struct FontLibraryResponse: Decodable {
    let repo_name: String
    let repo_author: String
    let fonts: [FontLibraryItem]
    let emojis: [FontLibraryItem]?
}

struct FontLibraryItem: Decodable, Identifiable {
    let name: String
    let url: String
    let format: String?

    var id: String { url }
    var pathExtension: String {
        URL(string: url)?.pathExtension.lowercased() ?? ""
    }
}

private let fontLibraryURL =
    URL(string: "https://raw.githubusercontent.com/rooootdev/larafonts/main/fonts.json")!

private enum FontOverwriteStore {
    static let fm = FileManager.default

    static var supportDirectory: URL {
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Samae", isDirectory: true)
    }

    static var fontsDirectory: URL {
        supportDirectory.appendingPathComponent("Fonts", isDirectory: true)
    }

    static var backupsDirectory: URL {
        supportDirectory.appendingPathComponent("FontBackups", isDirectory: true)
    }

    static func ensureDirectories() throws {
        try fm.createDirectory(at: fontsDirectory, withIntermediateDirectories: true)
        try fm.createDirectory(at: backupsDirectory, withIntermediateDirectories: true)
    }

    static func backupURL(for target: FontOverwriteTarget) -> URL {
        backupsDirectory.appendingPathComponent(target.rawValue + "-" + target.filename + ".backup")
    }

    static func hasBackup(for target: FontOverwriteTarget) -> Bool {
        fm.fileExists(atPath: backupURL(for: target).path)
    }

    static func importedFonts() -> [ImportedFont] {
        guard let files = try? fm.contentsOfDirectory(
            at: fontsDirectory, includingPropertiesForKeys: nil) else { return [] }
        return files
            .filter { ["ttf", "otf", "ttc"].contains($0.pathExtension.lowercased()) }
            .map { ImportedFont(name: $0.deletingPathExtension().lastPathComponent, url: $0) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

@MainActor
final class FontOverwriteModel: ObservableObject {
    @Published var target: FontOverwriteTarget = .standard
    @Published var fonts: [ImportedFont] = []
    @Published var backups: Set<FontOverwriteTarget> = []
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var alertMessage: String?
    @Published var lastMessage = ""
    @Published var offerRespring = false
    @Published var libraryFonts: [FontLibraryItem] = []
    @Published var libraryLoading = false
    @Published var libraryError: String?
    @Published var libraryName = "Samae Fonts"
    @Published var libraryAuthor = "Samae"

    init() {
        reload()
    }

    func reload() {
        fonts = FontOverwriteStore.importedFonts()
        backups = Set(FontOverwriteTarget.allCases.filter {
            FontOverwriteStore.hasBackup(for: $0)
        })
    }

    func loadLibrary() async {
        guard !libraryLoading else { return }
        libraryLoading = true
        libraryError = nil
        do {
            let (data, _) = try await URLSession.shared.data(from: fontLibraryURL)
            let repo = try JSONDecoder().decode(FontLibraryResponse.self, from: data)
            libraryName = repo.repo_name
            libraryAuthor = repo.repo_author
            libraryFonts = repo.fonts
        } catch {
            libraryError = error.localizedDescription
        }
        libraryLoading = false
    }

    func applyLibrary(_ item: FontLibraryItem) async {
        guard !busy else { return }
        let target = self.target
        if target.requiresTTC && item.pathExtension != "ttc" {
            alertMessage = L("Emoji overwrite requires a .ttc font file.")
            return
        }
        guard let url = URL(string: item.url) else {
            alertMessage = L("This font has an invalid download URL.")
            return
        }
        busy = true
        busyTitle = L("Downloading font…")
        offerRespring = false
        let targetTitle = target.title
        let targetPath = target.path
        let fontName = item.name
        let backupURL = FontOverwriteStore.backupURL(for: target)
        let hadBackup = FontOverwriteStore.hasBackup(for: target)
        let outcome = await Task.detached(priority: .userInitiated) { () -> (Bool, String) in
            guard SamaeTerminusAccess.ensureAccess() else {
                let reason = SamaeTerminusAccess.statusText
                return (false, reason.isEmpty ? "Terminus is not active." : reason)
            }
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                guard !data.isEmpty else {
                    return (false, "The downloaded font is empty.")
                }
                let original = try Hotd0g.readOptional(targetPath)
                guard let original, !original.isEmpty else {
                    return (false, "Could not read the original font at \(targetPath).")
                }
                if !hadBackup {
                    try FontOverwriteStore.ensureDirectories()
                    try original.write(to: backupURL, options: .atomic)
                }
                var error: NSString?
                if SamaeTerminusOverwriteFile(targetPath, data, &error) {
                    return (true, String(format: L("Replaced %@ with %@."), targetTitle, fontName))
                }
                return (false, (error as String?) ?? "The font could not be replaced.")
            } catch {
                return (false, error.localizedDescription)
            }
        }.value
        busy = false
        alertMessage = outcome.1
        if outcome.0 {
            lastMessage = outcome.1
            offerRespring = true
            reload()
        }
    }

    func importFont(_ url: URL) async {
        guard !busy else { return }
        busy = true
        busyTitle = L("Importing font…")
        let filename = url.lastPathComponent
        let outcome = await Task.detached(priority: .userInitiated) { () -> String? in
            do {
                try FontOverwriteStore.ensureDirectories()
                let destination = FontOverwriteStore.fontsDirectory
                    .appendingPathComponent(filename)
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if FontOverwriteStore.fm.fileExists(atPath: destination.path) {
                    try FontOverwriteStore.fm.removeItem(at: destination)
                }
                try FontOverwriteStore.fm.copyItem(at: url, to: destination)
                return nil
            } catch {
                return error.localizedDescription
            }
        }.value
        busy = false
        if let outcome {
            alertMessage = outcome
        } else {
            lastMessage = String(format: L("Imported %@."), filename)
            reload()
        }
    }

    func apply(_ font: ImportedFont) async {
        guard !busy else { return }
        let target = self.target
        if target.requiresTTC && font.url.pathExtension.lowercased() != "ttc" {
            alertMessage = L("Emoji overwrite requires a .ttc font file.")
            return
        }
        busy = true
        busyTitle = L("Replacing the font…")
        offerRespring = false
        let targetTitle = target.title
        let targetPath = target.path
        let fontPath = font.url.path
        let fontName = font.name
        let backupURL = FontOverwriteStore.backupURL(for: target)
        let hadBackup = FontOverwriteStore.hasBackup(for: target)
        let outcome = await Task.detached(priority: .userInitiated) { () -> (Bool, String) in
            guard SamaeTerminusAccess.ensureAccess() else {
                let reason = SamaeTerminusAccess.statusText
                return (false, reason.isEmpty ? "Terminus is not active." : reason)
            }
            do {
                let original = try Hotd0g.readOptional(targetPath)
                guard let original, !original.isEmpty else {
                    return (false, "Could not read the original font at \(targetPath).")
                }
                if !hadBackup {
                    try FontOverwriteStore.ensureDirectories()
                    try original.write(to: backupURL, options: .atomic)
                }
                guard FileManager.default.fileExists(atPath: fontPath) else {
                    return (false, "The imported font file is missing.")
                }
                let source = try Data(contentsOf: URL(fileURLWithPath: fontPath))
                var error: NSString?
                if SamaeTerminusOverwriteFile(targetPath, source, &error) {
                    return (true, String(format: L("Replaced %@ with %@."), targetTitle, fontName))
                }
                return (false, (error as String?) ?? "The font could not be replaced.")
            } catch {
                return (false, error.localizedDescription)
            }
        }.value
        busy = false
        alertMessage = outcome.1
        if outcome.0 {
            lastMessage = outcome.1
            offerRespring = true
            reload()
        }
    }

    func restoreOriginal() async {
        guard !busy else { return }
        let target = self.target
        let backupURL = FontOverwriteStore.backupURL(for: target)
        guard FileManager.default.fileExists(atPath: backupURL.path) else {
            alertMessage = L("No backup exists for this font yet.")
            return
        }
        busy = true
        busyTitle = L("Restoring the original font…")
        offerRespring = false
        let targetTitle = target.title
        let targetPath = target.path
        let outcome = await Task.detached(priority: .userInitiated) { () -> (Bool, String) in
            guard SamaeTerminusAccess.ensureAccess() else {
                let reason = SamaeTerminusAccess.statusText
                return (false, reason.isEmpty ? "Terminus is not active." : reason)
            }
            do {
                let backup = try Data(contentsOf: backupURL)
                var error: NSString?
                if SamaeTerminusOverwriteFile(targetPath, backup, &error) {
                    return (true, String(format: L("Restored the original %@ font."), targetTitle))
                }
                return (false, (error as String?) ?? "The original font could not be restored.")
            } catch {
                return (false, error.localizedDescription)
            }
        }.value
        busy = false
        alertMessage = outcome.1
        if outcome.0 {
            lastMessage = outcome.1
            offerRespring = true
        }
    }
}

struct FontOverwriteTool: View {
    @EnvironmentObject private var app: AppModel
    @AppStorage(AppThemeStore.key) private var themeID = "default"
    @StateObject private var model = FontOverwriteModel()
    @State private var showImporter = false
    @State private var previewFont: ImportedFont?

    var body: some View {
        List {
            Section {
                SamaeTabHero(icon: "textformat", tint: .purple,
                             title: L("Font Overwrite"),
                             detail: L("Replace the system font with a font you import"))
            }
            .samaeBannerRow()

            SamaeTerminusAccessNotice(isActive: app.isTerminusUser)

            if !model.lastMessage.isEmpty {
                Section {
                    ToolRow(icon: "text.document", tint: .purple, title: L("Last change"),
                            detail: model.lastMessage)
                }
                .themedCard()
            }

            Section {
                Picker(L("Target"), selection: $model.target) {
                    ForEach(FontOverwriteTarget.allCases) { target in
                        Text(target.title).tag(target)
                    }
                }
                .pickerStyle(.menu)
                DisclosureGroup(L("Details")) {
                    Text(model.target.path)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            } header: {
                Text(L("Target"))
            } footer: {
                Text(L("Replaces the chosen system font file. A respring is needed to see the change."))
            }
            .themedCard()

            Section {
                if model.fonts.isEmpty {
                    Text(L("No imported fonts yet."))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.fonts) { font in
                        Button {
                            previewFont = font
                        } label: {
                            ToolRow(icon: "textformat", tint: .purple, title: font.name, detail: L("Preview"))
                        }
                        .buttonStyle(.plain)
                        .disabled(model.busy)
                    }
                }
                Button {
                    showImporter = true
                } label: {
                    Label(L("Import Font"), systemImage: "plus")
                }
                .disabled(model.busy)
            } header: {
                Text(L("Fonts"))
            } footer: {
                Text(L("Tap an imported font to preview it. Emoji requires a .ttc file."))
            }
            .themedCard()

            Section {
                if model.libraryLoading {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(L("Loading the font library…"))
                    }
                } else if let error = model.libraryError {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("The font library could not be loaded."))
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button(L("Retry")) {
                        Task { await model.loadLibrary() }
                    }
                    .disabled(model.busy)
                } else if model.libraryFonts.isEmpty {
                    Text(L("No fonts in the library."))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.libraryFonts) { item in
                        Button {
                            Task { await model.applyLibrary(item) }
                        } label: {
                            ToolRow(icon: "arrow.down.circle", tint: .indigo, title: item.name, detail: "")
                        }
                        .buttonStyle(.plain)
                        .disabled(model.busy || model.target == .emoji || !app.isTerminusUser)
                    }
                }
            } header: {
                Text(L("Font Library"))
            } footer: {
                if model.target == .emoji {
                    Text(L("The default library contains standard fonts. Import a .ttc font to change Emoji."))
                } else {
                    Text(String(format: L("Fonts from %@. Tap one to download it and apply it to the selected target."),
                                "Samae Font Library"))
                }
            }
            .themedCard()

            Section {
                Button {
                    Task { await model.restoreOriginal() }
                } label: {
                    Label(L("Restore Original Font"), systemImage: "arrow.uturn.backward")
                }
                .disabled(model.busy || !app.isTerminusUser || !model.backups.contains(model.target))
                Text(L("The original is backed up before Samae's first overwrite, and can be restored at any time."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text(L("Restore"))
            }
            .themedCard()

            if model.offerRespring {
                Section {
                    Button {
                        app.respring()
                    } label: {
                        Label(L("Refresh SpringBoard"), systemImage: "arrow.triangle.2.circlepath")
                    }
                } footer: {
                    Text(L("SpringBoard reloads the chosen font after a refresh."))
                }
                .themedCard()
            }

        }
        .navigationTitle(L("Font Overwrite"))
        .navigationBarTitleDisplayMode(.inline)
        .themedScreenBackground(themeID)
        .sheet(item: $previewFont) { font in
            ImportedFontPreview(font: font, target: model.target.title, canApply: app.isTerminusUser && !model.busy) {
                previewFont = nil
                Task { await model.apply(font) }
            }
        }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.font],
                      allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    Task { await model.importFont(url) }
                }
            case .failure(let error):
                model.alertMessage = error.localizedDescription
            }
        }
        .task {
            if model.libraryFonts.isEmpty && model.libraryError == nil {
                await model.loadLibrary()
            }
        }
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

private struct ImportedFontPreview: View {
    let font: ImportedFont
    let target: String
    let canApply: Bool
    let apply: () -> Void

    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .title) private var sampleSize = 36
    @State private var sample = ""
    @State private var graphicsFont: CGFont?
    @State private var loading = true

    private var previewFace: Font? {
        guard let graphicsFont else { return nil }
        return Font(CTFontCreateWithGraphicsFont(graphicsFont, sampleSize, nil, nil))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(font.name)
                        .font(.title2.bold())
                        .fixedSize(horizontal: false, vertical: true)
                    if loading {
                        ProgressView(L("Loading…"))
                    } else if let previewFace {
                        Text(sample.isEmpty ? "Aa Bb Cc\n1234567890" : sample)
                            .font(previewFace)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .samaePanel()
                        TextField(L("Preview"), text: $sample, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                    } else {
                        Label(L("Preview unavailable"), systemImage: "textformat")
                            .foregroundStyle(.secondary)
                    }
                    LabeledContent(L("Target"), value: target)
                    Button(action: apply) {
                        Label(L("Apply"), systemImage: "checkmark")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SamaeActionStyle(prominent: true))
                    .disabled(!canApply)
                }
                .padding(20)
            }
            .samaeScreen()
            .navigationTitle(L("Preview"))
            .navigationBarTitleDisplayMode(.inline)
            .task(id: font.url) {
                let url = font.url
                let face = await Task.detached(priority: .utility) {
                    CGDataProvider(url: url as CFURL).flatMap(CGFont.init)
                }.value
                guard !Task.isCancelled else { return }
                graphicsFont = face
                loading = false
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { dismiss() }
                }
            }
        }
    }
}
