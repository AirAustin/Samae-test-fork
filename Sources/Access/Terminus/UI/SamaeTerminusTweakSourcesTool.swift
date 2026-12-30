// SPDX-License-Identifier: GPL-3.0-only
//
//  SamaeTerminusTweakSourcesTool.swift
//  Samae
//
//  User-added tweak sources, downloaded JavaScript packages, and the queue.

import SwiftUI

private let samaeSuggestedSourceURL =
    "https://raw.githubusercontent.com/MinePlayer16/MinePlayer16.github.io/refs/heads/main/repotweaks.json"

struct SamaeTerminusTweakSourcesTool: View {
    @EnvironmentObject private var app: AppModel
    @AppStorage(AppThemeStore.key) private var themeID = "default"
    @ObservedObject private var model = SamaeTerminusTweakSourcesModel.shared
    @State private var showAddSource = false
    @State private var showQueue = false
    @State private var addURL = ""

    var body: some View {
        List {
            Section {
                SamaeTabHero(icon: "tray.and.arrow.down.fill", tint: .indigo,
                             title: L("Tweak Sources"),
                             detail: L("Add repositories, download packages and review the queue"))
            }
            .samaeBannerRow()

            if !model.message.isEmpty {
                Section {
                    ToolRow(icon: "info.circle", tint: .indigo, title: L("Status"), detail: model.message)
                }
                .themedCard()
            }

            Section {
                Label(L("Third-party JavaScript"), systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(L("Packages from sources are downloaded JavaScript tweaks. They run with Terminus SpringBoard privileges when you start Live Tweaks. Only add sources you trust. A misbehaving script can freeze or restart SpringBoard."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(String(format: L("%d package(s) installed. They run from Live Tweaks while “Run downloaded JavaScript tweaks” is on."), model.installedCount))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .themedCard()

            Section {
                if model.sources.isEmpty {
                    Text(L("No sources yet. Add an HTTPS repository JSON URL to browse its packages."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(model.sources, id: \.self) { source in
                    sourceRow(source)
                }
                Button {
                    addURL = ""
                    showAddSource = true
                } label: {
                    Label(L("Add Source"), systemImage: "plus")
                }
                if !model.sources.isEmpty {
                    Button {
                        Task { await model.refreshAll() }
                    } label: {
                        Label(L("Refresh All Sources"), systemImage: "arrow.clockwise")
                    }
                    .disabled(model.busy)
                }
            } header: {
                Text(L("Sources"))
            } footer: {
                Text(L("Sources must use HTTPS. Each source must return the Samae-compatible repository JSON with a “tweaks” array."))
            }
            .themedCard()

            ForEach(model.sources, id: \.self) { source in
                let items = model.packages(for: source)
                Section {
                    if items.isEmpty {
                        Text(L("No packages are cached for this source. Refresh it or check its URL."))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(items) { package in
                        NavigationLink {
                            SamaeTerminusTweakPackageDetail(package: package)
                        } label: {
                            packageRow(package)
                        }
                    }
                } header: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(repoName(for: source))
                        Text(sourceHost(source)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(L("Tweak Sources"))
        .navigationBarTitleDisplayMode(.inline)
        .themedScreenBackground(themeID)
        .safeAreaInset(edge: .bottom) {
            if !model.pending.isEmpty {
                queueBar
            }
        }
        .overlay {
            if model.busy { BusyOverlay(title: model.busyTitle, log: []) }
        }
        .animation(.easeInOut(duration: 0.18), value: model.busy)
        .sheet(isPresented: $showAddSource) {
            NavigationStack {
                Form {
                    if model.busy {
                        Section {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text(model.busyTitle)
                            }
                        }
                    }
                    Section {
                        TextField(L("Repository JSON URL"), text: $addURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                        Button {
                            addURL = samaeSuggestedSourceURL
                        } label: {
                            Label(L("Use Suggested Source"), systemImage: "link")
                        }
                    } footer: {
                        Text(L("The suggested source is the third-party repository from the upstream tweak community. It is not operated by Samae. Add only sources you trust."))
                    }
                    Section {
                        Text(L("Adding a source downloads its package list. Nothing runs until you apply the queue and start Live Tweaks."))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .navigationTitle(L("Add Source"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L("Cancel")) { showAddSource = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Add")) {
                            Task {
                                if await model.addSource(addURL) {
                                    showAddSource = false
                                }
                            }
                        }
                        .disabled(model.busy || addURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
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
        .sheet(isPresented: $showQueue) {
            SamaeTerminusQueueReview()
        }
        .alert(Brand.name, isPresented: Binding(
            get: { model.alertMessage != nil && !showAddSource && !showQueue },
            set: { if !$0 { model.alertMessage = nil } }
        )) {
            Button(L("OK")) { model.alertMessage = nil }
        } message: {
            Text(model.alertMessage ?? "")
        }
        .onAppear { model.reload() }
    }

    private var queueBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(String(format: L("%d change(s) queued"), model.pending.count))
                    .font(.headline)
                Text(model.installedCount == 0
                     ? L("Apply to download and install")
                     : L("Apply, then start Live Tweaks"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(L("Review")) { showQueue = true }
                .buttonStyle(.bordered)
            Button(L("Apply")) {
                Task { await model.applyAll() }
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.busy)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial)
        .overlay(alignment: .top) { Divider() }
    }

    private func sourceRow(_ source: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "globe")
                .foregroundStyle(.indigo)
            VStack(alignment: .leading, spacing: 2) {
                Text(repoName(for: source)).foregroundStyle(.primary)
                Text(sourceHost(source)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                Task { await model.refreshSource(source) }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .disabled(model.busy)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                model.removeSource(source)
            } label: {
                Label(L("Remove"), systemImage: "trash")
            }
        }
    }

    private func packageRow(_ package: SamaeTerminusRepoPackage) -> some View {
        HStack(spacing: 12) {
            Image(systemName: package.symbol.isEmpty ? "puzzlepiece.extension" : package.symbol)
                .font(.title3)
                .foregroundStyle(package.installed ? .green : .indigo)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(package.name).foregroundStyle(.primary)
                if !package.detail.isEmpty {
                    Text(package.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                HStack(spacing: 6) {
                    if package.installed { Text(L("Installed")).foregroundStyle(.green) }
                    if package.hasUpdate { Text(L("Update available")).foregroundStyle(.orange) }
                    if let intent = model.queueIntent(for: package) {
                        Text(intent == .install ? L("Queued to install") : L("Queued to remove"))
                            .foregroundStyle(.blue)
                    }
                    if package.installDisabled {
                        Text(L("Unsupported")).foregroundStyle(.red)
                    }
                }
                .font(.caption)
            }
            Spacer()
            if package.hasUpdate || model.queueIntent(for: package) == .install {
                Image(systemName: "arrow.down.circle")
                    .foregroundStyle(.indigo)
            }
        }
    }

    private func repoName(for source: String) -> String {
        model.packages.first { $0.sourceURL == source }?.repoName ?? source
    }

    private func sourceHost(_ source: String) -> String {
        URLComponents(string: source)?.host ?? source
    }
}

private struct SamaeTerminusTweakPackageDetail: View {
    @EnvironmentObject private var app: AppModel
    @AppStorage(AppThemeStore.key) private var themeID = "default"
    @ObservedObject private var model = SamaeTerminusTweakSourcesModel.shared
    let package: SamaeTerminusRepoPackage

    private var current: SamaeTerminusRepoPackage {
        model.packages.first { $0.id == package.id } ?? package
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: current.symbol.isEmpty ? "puzzlepiece.extension" : current.symbol)
                        .font(.largeTitle)
                        .foregroundStyle(.indigo)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(current.name).font(.headline)
                        Text(current.author.isEmpty ? current.repoName : current.author)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .themedCard()

            Section {
                if !current.detail.isEmpty {
                    Text(current.detail)
                }
                LabeledContent(L("Version"), value: current.version.isEmpty ? "—" : current.version)
                if current.installed {
                    LabeledContent(L("Installed version"), value: current.installedVersion.isEmpty ? "—" : current.installedVersion)
                }
                LabeledContent(L("Source"), value: current.repoName)
                LabeledContent(L("Identifier"), value: current.tweakID)
                if !current.compatibilityNote.isEmpty {
                    Text(current.compatibilityNote)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if current.installDisabled {
                    Label(current.unsupportedReason, systemImage: "xmark.octagon.fill")
                        .foregroundStyle(.red)
                }
            } header: {
                Text(L("Package"))
            }
            .themedCard()

            Section {
                let intent = model.queueIntent(for: current)
                if let intent {
                    Label(intent == .install ? L("Queued to install") : L("Queued to remove"),
                          systemImage: "checklist")
                        .foregroundStyle(.blue)
                    Button(L("Remove from Queue")) {
                        model.toggleQueue(current)
                    }
                } else {
                    if current.installed && current.hasUpdate {
                        Button {
                            model.queueInstall(current)
                        } label: {
                            Label(L("Queue Update"), systemImage: "arrow.down.circle")
                        }
                        Button {
                            model.queueUninstall(current)
                        } label: {
                            Label(L("Queue Removal"), systemImage: "trash")
                        }
                    } else {
                        Button {
                            model.toggleQueue(current)
                        } label: {
                            Label(current.installed ? L("Queue Removal") : L("Queue Install"),
                                  systemImage: current.installed ? "trash" : "plus")
                        }
                        .disabled(!current.installed && current.installDisabled)
                    }
                }
                Text(current.installed
                     ? L("This package is installed. Start Live Tweaks and enable downloaded JavaScript tweaks to run it.")
                     : L("Applying the queue downloads this package's JavaScript file. Start Live Tweaks to run it."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text(L("Install Queue"))
            } footer: {
                Text(L("Downloaded tweaks are third-party code and run with Terminus SpringBoard privileges. Only install packages you trust."))
            }
            .themedCard()
        }
        .navigationTitle(current.name)
        .navigationBarTitleDisplayMode(.inline)
        .themedScreenBackground(themeID)
    }
}

private struct SamaeTerminusQueueReview: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var model = SamaeTerminusTweakSourcesModel.shared
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            List {
                if model.pending.isEmpty {
                    Section {
                        Text(L("The queue is empty."))
                            .foregroundStyle(.secondary)
                    }
                    .themedCard()
                }
                let installs = model.pending.filter { $0.intent == .install }
                let removals = model.pending.filter { $0.intent == .uninstall }
                if !installs.isEmpty {
                    Section {
                        ForEach(installs) { item in
                            queueRow(item)
                        }
                    } header: {
                        Text(L("Pending Installs"))
                    }
                    .themedCard()
                }
                if !removals.isEmpty {
                    Section {
                        ForEach(removals) { item in
                            queueRow(item)
                        }
                    } header: {
                        Text(L("Pending Removals"))
                    }
                    .themedCard()
                }
                if !model.pending.isEmpty {
                    Section {
                        Button {
                            Task { await model.applyAll() }
                        } label: {
                            Label(L("Apply All Queued Changes"), systemImage: "checkmark.circle")
                        }
                        .disabled(model.busy)
                        Button(role: .destructive) {
                            confirmClear = true
                        } label: {
                            Label(L("Clear Queue"), systemImage: "trash")
                        }
                        .disabled(model.busy)
                    } footer: {
                        Text(L("Applying downloads and installs or removes only the queued packages. Other installed tweaks keep their current settings. Start Live Tweaks to run installed JavaScript tweaks."))
                    }
                    .themedCard()
                }
            }
            .samaeScreen()
            .navigationTitle(L("Install Queue"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { dismiss() }
                }
            }
            .overlay {
                if model.busy { BusyOverlay(title: model.busyTitle, log: []) }
            }
            .alert(Brand.name, isPresented: Binding(
                get: { model.alertMessage != nil },
                set: { if !$0 { model.alertMessage = nil } }
            )) {
                Button(L("OK")) { model.alertMessage = nil }
            } message: {
                Text(model.alertMessage ?? "")
            }
            .confirmationDialog(L("Clear the install queue?"), isPresented: $confirmClear, titleVisibility: .visible) {
                Button(L("Clear Queue"), role: .destructive) { model.clearQueue() }
                Button(L("Cancel"), role: .cancel) {}
            } message: {
                Text(L("No downloaded packages or installed tweaks are removed. Only pending changes are cleared."))
            }
        }
    }

    private func queueRow(_ item: SamaeTerminusRepoPending) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.intent == .install ? "arrow.down.circle" : "trash")
                .foregroundStyle(item.intent == .install ? .indigo : .red)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                Text(item.sourceURL)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button(L("Apply")) {
                Task { await model.apply([item]) }
            }
            .buttonStyle(.borderless)
            .disabled(model.busy)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                model.removePending(item)
            } label: {
                Label(L("Remove"), systemImage: "trash")
            }
        }
    }
}
