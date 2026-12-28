// SPDX-License-Identifier: GPL-3.0-only
//
//  HomeScreenLayoutTool.swift
//  Sort the Home Screen pages (by name, Apple-first, or grouped by first
//  letter) with a live preview — real app icons where available — before
//  applying. Folders and the dock are kept.
//
import SwiftUI
import UIKit

@MainActor
final class HomeLayoutModel: ObservableObject {
    @Published var mode: IconLayout.SortMode = .nameAsc
    @Published var pages: [[HomeLayoutStore.SlotInfo]] = []
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var log: [String] = []
    @Published var alertMessage: String?
    @Published var offerRespring = false
    @Published var loaded = false
    @Published var hasBackup = false

    func load() async {
        guard !busy else { return }
        busy = true; busyTitle = L("Reading Home Screen…")
        let result: Result<Bool, Error> = await Task.detached(priority: .userInitiated) {
            do {
                try HomeLayoutStore.shared.load()
                return .success(HomeLayoutStore.shared.hasBackup())
            } catch {
                return .failure(error)
            }
        }.value
        busy = false
        switch result {
        case .success(let backup):
            loaded = true
            hasBackup = backup
            await rebuild()
        case .failure(let error):
            alertMessage = error.localizedDescription
        }
    }

    func rebuild() async {
        guard loaded else { return }
        let m = mode
        pages = await Task.detached(priority: .userInitiated) {
            HomeLayoutStore.shared.preview(mode: m)
        }.value
    }

    func apply() async {
        guard loaded, !busy else { return }
        busy = true; busyTitle = L("Applying layout…")
        let m = mode
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do { try HomeLayoutStore.shared.applySorted(mode: m); return .success(()) }
            catch { return .failure(error) }
        }.value
        busy = false
        switch result {
        case .success:
            hasBackup = true
            offerRespring = true
            alertMessage = L("Layout applied. Refresh SpringBoard to see the new order.")
        case .failure(let error):
            alertMessage = error.localizedDescription
        }
    }

    func backupNow() async {
        guard !busy else { return }
        busy = true; busyTitle = L("Backing up…")
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do { try HomeLayoutStore.shared.backupCurrent(); return .success(()) }
            catch { return .failure(error) }
        }.value
        busy = false
        switch result {
        case .success: hasBackup = true; alertMessage = L("Layout backed up.")
        case .failure(let error): alertMessage = error.localizedDescription
        }
    }

    func restore() async {
        guard !busy else { return }
        busy = true; busyTitle = L("Restoring…")
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do { try HomeLayoutStore.shared.restoreBackup(); return .success(()) }
            catch { return .failure(error) }
        }.value
        busy = false
        switch result {
        case .success:
            offerRespring = true
            alertMessage = L("Layout restored. Refresh SpringBoard to see it.")
            await rebuild()
        case .failure(let error):
            alertMessage = error.localizedDescription
        }
    }
}

/// One preview tile: a real app icon when the bundle ships a loose PNG,
/// otherwise a folder glyph (folders) or a placeholder (apps without one).
private struct SlotTile: View {
    let slot: HomeLayoutStore.SlotInfo
    @State private var webClipIcon: UIImage?

    var body: some View {
        if slot.isFolder {
            tile(Color.gray.opacity(0.25), symbol: "folder.fill")
        } else if let path = slot.iconPath {
            Group {
                if let webClipIcon {
                    Image(uiImage: webClipIcon).resizable().scaledToFill()
                } else {
                    tile(Color.accentColor.opacity(0.15), symbol: "safari")
                }
            }
            .frame(width: 46, height: 46)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .task(id: path) {
                webClipIcon = nil
                webClipIcon = await Task.detached(priority: .utility) { WebClipIndex.image(atPath: path) }.value
            }
        } else {
            AppIconView(bundleID: slot.bundleID ?? "", name: slot.name, size: 46)
        }
    }

    private func tile(_ fill: Color, symbol: String) -> some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(fill)
            .overlay(Image(systemName: symbol).foregroundStyle(.secondary))
            .frame(width: 46, height: 46)
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct HomeScreenLayoutTool: View {
    @EnvironmentObject private var app: AppModel
    @StateObject private var model = HomeLayoutModel()
    @AppStorage(AppThemeStore.key) private var themeID = "default"

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        List {
            Section {
                Picker(L("Sort by"), selection: $model.mode) {
                    Text(L("Name A–Z")).tag(IconLayout.SortMode.nameAsc)
                    Text(L("Name Z–A")).tag(IconLayout.SortMode.nameDesc)
                    Text(L("Apple apps first")).tag(IconLayout.SortMode.appleFirst)
                    Text(L("Group by first letter")).tag(IconLayout.SortMode.firstLetter)
                }
                .pickerStyle(.inline)
            } header: {
                Text(L("Sort mode"))
            } footer: {
                Text(L("Reorders your Home Screen pages. The dock and folder contents are left as they are."))
            }
            .themedCard()

            if model.loaded {
                ForEach(Array(model.pages.enumerated()), id: \.offset) { index, page in
                    Section {
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(Array(page.enumerated()), id: \.offset) { _, slot in
                                VStack(spacing: 4) {
                                    SlotTile(slot: slot)
                                    Text(slot.name)
                                        .font(.caption2)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    if slot.isFolder {
                                        Text(String(format: L("%d apps"), slot.count))
                                            .font(.system(size: 9))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .padding(.vertical, 4)
                    } header: {
                        Text(String(format: L("Page %d"), index + 1))
                    }
                    .themedCard()
                }
            }

            Section {
                Button(L("Back up current layout")) { Task { await model.backupNow() } }
                Button { Task { await model.restore() } } label: {
                    Text(L("Restore layout backup"))
                }
                .disabled(!model.hasBackup)
            } header: {
                Text(L("Backup"))
            } footer: {
                Text(L("A backup is saved automatically the first time you apply, so you can always restore your original layout."))
            }
            .themedCard()
        }
        .navigationTitle(L("Home Screen Layout"))
        .navigationBarTitleDisplayMode(.inline)
        .themedScreenBackground(themeID)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("Apply")) { Task { await model.apply() } }
                    .fontWeight(.semibold)
                    .disabled(model.busy || !model.loaded)
            }
        }
        .task { if !model.loaded { await model.load() } }
        .onChange(of: model.mode) { Task { await model.rebuild() } }
        .overlay { if model.busy { BusyOverlay(title: model.busyTitle, log: model.log) } }
        .animation(.easeInOut(duration: 0.18), value: model.busy)
        .alert(Brand.name, isPresented: Binding(
            get: { model.alertMessage != nil },
            set: { if !$0 { model.alertMessage = nil } }
        )) {
            if model.offerRespring {
                Button(L("Refresh SpringBoard")) { model.alertMessage = nil; model.offerRespring = false; app.respring() }
                Button(L("Later"), role: .cancel) { model.alertMessage = nil; model.offerRespring = false }
            } else {
                Button(L("OK")) { model.alertMessage = nil }
            }
        } message: {
            Text(model.alertMessage ?? "")
        }
    }
}
