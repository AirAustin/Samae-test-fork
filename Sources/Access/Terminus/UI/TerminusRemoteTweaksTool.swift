// SPDX-License-Identifier: GPL-3.0-only
//
//  TerminusRemoteTweaksTool.swift
//  Samae
//
//  Additional Terminus TaskRop SpringBoard actions that are available only
//  while Terminus access is active.

import SwiftUI

@MainActor
final class TerminusRemoteTweaksModel: ObservableObject {
    @Published var busy = false
    @Published var alertMessage: String?
    @Published var status = ""
    @Published var hudValue = -1

    private func finish(_ outcome: (Bool, String)) {
        busy = false
        if outcome.0 {
            status = outcome.1
        } else {
            alertMessage = outcome.1
        }
    }

    private func run(_ operation: @escaping () -> (Bool, String)) async {
        guard !busy else { return }
        busy = true
        let outcome = await Task.detached(priority: .userInitiated) {
            operation()
        }.value
        finish(outcome)
    }

    func applyTimeFormat(_ format: String) async {
        guard !busy else { return }
        await run {
            guard TerminusAccess.ensureAccess() else {
                return (false, TerminusAccess.statusText.isEmpty
                    ? "Terminus is not active." : TerminusAccess.statusText)
            }
            var error: NSString?
            let ok = SamaeTerminusSetStatusBarTimeFormat(format, &error)
            return ok
                ? (true, L("The status bar time format was applied."))
                : (false, (error as String?) ?? "SpringBoard did not accept the format.")
        }
    }

    func applyGrid(columns: Int, rows: Int) async {
        guard !busy else { return }
        await run {
            guard TerminusAccess.ensureAccess() else {
                return (false, TerminusAccess.statusText.isEmpty
                    ? "Terminus is not active." : TerminusAccess.statusText)
            }
            var error: NSString?
            let ok = SamaeTerminusSetHomeScreenGrid(columns, rows, &error)
            return ok
                ? (true, L("The Home Screen grid was applied."))
                : (false, (error as String?) ?? "SpringBoard did not accept the grid.")
        }
    }

    func enableUpsideDown() async {
        guard !busy else { return }
        await run {
            guard TerminusAccess.ensureAccess() else {
                return (false, TerminusAccess.statusText.isEmpty
                    ? "Terminus is not active." : TerminusAccess.statusText)
            }
            var error: NSString?
            let ok = SamaeTerminusEnableUpsideDown(&error)
            return ok
                ? (true, L("Portrait upside-down rotation was enabled."))
                : (false, (error as String?) ?? "SpringBoard did not accept the change.")
        }
    }

    func enableDebugOverlay() async {
        guard !busy else { return }
        await run {
            guard TerminusAccess.ensureAccess() else {
                return (false, TerminusAccess.statusText.isEmpty
                    ? "Terminus is not active." : TerminusAccess.statusText)
            }
            var error: NSString?
            let ok = SamaeTerminusEnableDebugOverlay(&error)
            return ok
                ? (true, L("The UIKit Debug Overlay is ready. Double-tap the status bar to open it."))
                : (false, (error as String?) ?? "SpringBoard did not accept the overlay.")
        }
    }

    func refreshHUD() async {
        guard !busy, TerminusAccess.isActive else { return }
        busy = true
        let (value, error) = await Task.detached(priority: .userInitiated) {
            () -> (Int, String?) in
            guard TerminusAccess.ensureAccess() else {
                return (-1, TerminusAccess.statusText.isEmpty
                    ? "Terminus is not active." : TerminusAccess.statusText)
            }
            var error: NSString?
            let value = SamaeTerminusGetPerformanceHUD(&error)
            return (Int(value), error as String?)
        }.value
        busy = false
        if let error {
            alertMessage = error
        } else {
            hudValue = value
        }
    }

    func applyHUD(_ selection: Int) async {
        guard !busy else { return }
        await run {
            guard TerminusAccess.ensureAccess() else {
                return (false, TerminusAccess.statusText.isEmpty
                    ? "Terminus is not active." : TerminusAccess.statusText)
            }
            var error: NSString?
            let ok = SamaeTerminusSetPerformanceHUD(selection, &error)
            return ok
                ? (true, L("The Performance HUD setting was applied."))
                : (false, (error as String?) ?? "SpringBoard did not accept the HUD setting.")
        }
        if alertMessage == nil {
            hudValue = selection
        }
    }
}

struct TerminusRemoteTweaksTool: View {
    @EnvironmentObject private var app: AppModel
    @AppStorage(AppThemeStore.key) private var themeID = "default"
    @StateObject private var model = TerminusRemoteTweaksModel()

    @State private var dateFormat = "HH:mm"
    @State private var columns = 4
    @State private var rows = 6
    @State private var hudSelection = -1

    private let hudOptions: [(String, Int)] = [
        ("Off", -1), ("Basic", 0), ("Backdrops", 1), ("Particles", 2),
        ("Full", 3), ("Power", 5), ("EDR", 7), ("Glitches", 8),
        ("GPU Time", 9), ("Memory Bandwidth", 10),
    ]

    var body: some View {
        List {
            Section {
                SamaeTabHero(icon: "wrench.and.screwdriver.fill", tint: .indigo,
                             title: L("Terminus Remote Tweaks"),
                             detail: L("Additional SpringBoard runtime changes from Terminus"))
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
                TextField(L("Date format"), text: $dateFormat)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button {
                    Task { await model.applyTimeFormat(dateFormat) }
                } label: {
                    Label(L("Apply Status Bar Format"), systemImage: "clock")
                }
                .disabled(model.busy || !app.isTerminusUser)
            } header: {
                Text(L("Status Bar"))
            } footer: {
                Text(L("Example: HH:mm. The clock updates at the next minute."))
            }
            .themedCard()

            Section {
                Stepper(value: $columns, in: 1...10) {
                    LabeledContent(L("Columns"), value: "\(columns)")
                }
                Stepper(value: $rows, in: 1...10) {
                    LabeledContent(L("Rows"), value: "\(rows)")
                }
                Button {
                    Task { await model.applyGrid(columns: columns, rows: rows) }
                } label: {
                    Label(L("Apply Home Screen Grid"), systemImage: "square.grid.3x3")
                }
                .disabled(model.busy || !app.isTerminusUser)
            } header: {
                Text(L("Home Screen Grid"))
            } footer: {
                Text(L("Changes SpringBoard at runtime. The grid returns after a respring."))
            }
            .themedCard()

            Section {
                Button {
                    Task { await model.enableUpsideDown() }
                } label: {
                    Label(L("Enable Upside Down"), systemImage: "arrow.up.arrow.down")
                }
                .disabled(model.busy || !app.isTerminusUser)

                Button {
                    Task { await model.enableDebugOverlay() }
                } label: {
                    Label(L("Enable UIKit Debug Overlay"), systemImage: "ladybug")
                }
                .disabled(model.busy || !app.isTerminusUser)
            } header: {
                Text(L("SpringBoard"))
            } footer: {
                Text(L("After enabling the overlay, double-tap the status bar to open it."))
            }
            .themedCard()

            Section {
                Picker(L("Performance HUD"), selection: $hudSelection) {
                    ForEach(hudOptions, id: \.1) { option in
                        Text(L(option.0)).tag(option.1)
                    }
                }
                Button {
                    Task { await model.applyHUD(hudSelection) }
                } label: {
                    Label(L("Apply Performance HUD"), systemImage: "speedometer")
                }
                .disabled(model.busy || !app.isTerminusUser)
                Button {
                    Task { await model.refreshHUD() }
                } label: {
                    Label(L("Read Current HUD"), systemImage: "arrow.clockwise")
                }
                .disabled(model.busy || !app.isTerminusUser)
            } header: {
                Text(L("Performance HUD"))
            } footer: {
                Text(L("Uses SpringBoard's CoreAnimation render server debug HUD."))
            }
            .themedCard()

            if !model.status.isEmpty {
                Section {
                    Label(model.status, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
                .themedCard()
            }
        }
        .navigationTitle(L("Terminus Remote Tweaks"))
        .navigationBarTitleDisplayMode(.inline)
        .themedScreenBackground(themeID)
        .overlay {
            if model.busy { BusyOverlay(title: L("Talking to SpringBoard…"), log: []) }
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
        .onAppear {
            guard app.isTerminusUser else { return }
            Task {
                await model.refreshHUD()
                hudSelection = model.hudValue
            }
        }
    }
}
