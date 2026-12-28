// SPDX-License-Identifier: GPL-3.0-only
//
//  SpringBoardTweaksTools.swift
//  Samae
//
//  Terminus's 5 App Dock and Hide Labels features, driven through Terminus's
//  SpringBoard RemoteCall engine. Both changes live in SpringBoard's runtime
//  state, so a respring resets them.

import SwiftUI

enum SpringBoardTweakKind {
    case fiveAppDock
    case hideLabels

    var title: String {
        switch self {
        case .fiveAppDock: return L("5 App Dock")
        case .hideLabels: return L("Hide Labels")
        }
    }

    var detail: String {
        switch self {
        case .fiveAppDock: return L("Put five icons in the Dock")
        case .hideLabels: return L("Hide the labels under Home Screen icons")
        }
    }

    var icon: String {
        switch self {
        case .fiveAppDock: return "rectangle.bottomthird.inset.filled"
        case .hideLabels: return "eye.slash"
        }
    }

    var applyTitle: String {
        switch self {
        case .fiveAppDock: return L("Apply 5 App Dock")
        case .hideLabels: return L("Hide Labels")
        }
    }

    var busyTitle: String {
        switch self {
        case .fiveAppDock: return L("Applying the 5 App Dock…")
        case .hideLabels: return L("Hiding icon labels…")
        }
    }

    var successMessage: String {
        switch self {
        case .fiveAppDock:
            return L("The Dock now uses five icons.")
        case .hideLabels:
            return L("Home Screen icon labels are hidden.")
        }
    }

    var note: String {
        switch self {
        case .fiveAppDock:
            return L("This changes SpringBoard at runtime. Apply it again after SpringBoard restarts or you respring.")
        case .hideLabels:
            return L("This changes SpringBoard at runtime. Labels return after SpringBoard restarts or you respring; run it again then.")
        }
    }
}

@MainActor
final class SpringBoardTweakModel: ObservableObject {
    let kind: SpringBoardTweakKind
    @Published var busy = false
    @Published var alertMessage: String?

    init(kind: SpringBoardTweakKind) {
        self.kind = kind
    }

    func apply() async {
        guard !busy else { return }
        busy = true
        let kind = self.kind
        let outcome = await Task.detached(priority: .userInitiated) { () -> (Bool, String) in
            guard TerminusAccess.ensureAccess() else {
                return (false, TerminusAccess.statusText.isEmpty
                    ? "Terminus is not active." : TerminusAccess.statusText)
            }
            var error: NSString?
            let ok: Bool
            switch kind {
            case .fiveAppDock:
                ok = SamaeTerminusSetDockIcons(5, &error)
            case .hideLabels:
                ok = SamaeTerminusHideIconLabels(&error)
            }
            if ok { return (true, kind.successMessage) }
            let message = (error as String?) ?? "SpringBoard did not accept the change."
            return (false, message)
        }.value
        busy = false
        alertMessage = outcome.1
    }
}

struct SpringBoardTweakTool: View {
    let kind: SpringBoardTweakKind
    @EnvironmentObject private var app: AppModel
    @AppStorage(AppThemeStore.key) private var themeID = "default"
    @StateObject private var model: SpringBoardTweakModel

    init(kind: SpringBoardTweakKind) {
        self.kind = kind
        _model = StateObject(wrappedValue: SpringBoardTweakModel(kind: kind))
    }

    var body: some View {
        List {
            Section {
                SamaeTabHero(icon: kind.icon, tint: .indigo,
                             title: kind.title, detail: kind.detail)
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
                Button {
                    Task { await model.apply() }
                } label: {
                    Label(kind.applyTitle, systemImage: kind.icon)
                }
                .disabled(model.busy || !app.isTerminusUser)
            } footer: {
                Text(L("Requires Terminus access on iOS 27.0–27.2.1."))
            }
            .themedCard()

            Section {
                Text(kind.note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .themedCard()
        }
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .themedScreenBackground(themeID)
        .overlay {
            if model.busy { BusyOverlay(title: kind.busyTitle, log: []) }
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
