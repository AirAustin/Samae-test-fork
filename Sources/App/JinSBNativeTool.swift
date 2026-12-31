// SPDX-License-Identifier: GPL-3.0-only
//
//  JinSBNativeTool.swift
//  Opt-in JinSB 1.0.13 native SpringBoard hook runtime, embedded as its own
//  framework. Its Terminus engine is separate from Samae's; the two are never
//  active together.
//

import SwiftUI
import UIKit

private struct JinSBNativeController: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        SamaeJinSBNativeCreateViewController()
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}

private struct JinSBNativeHostView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClose = false

    var body: some View {
        NavigationStack {
            JinSBNativeController()
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(L("JinSB Native"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L("Close")) {
                            if SamaeJinSBNativeRuntimeReady() {
                                confirmClose = true
                            } else {
                                dismiss()
                            }
                        }
                    }
                }
                .alert(L("Native hooks are still active"), isPresented: $confirmClose) {
                    Button(L("Close Screen")) { dismiss() }
                    Button(L("Stay"), role: .cancel) {}
                } message: {
                    Text(L("JinSB cannot remove its SpringBoard hook channel without ending this process. Close Samae from the app switcher to return to Samae's own Terminus mode. Keeping Samae running keeps the native tweaks active."))
                }
        }
    }
}

struct JinSBNativeTool: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(AppThemeStore.key) private var themeID = "default"
    @State private var preparing = false
    @State private var showRuntime = false
    @State private var confirmStart = false

    private var supported: Bool { SamaeTerminusAccess.isSupported }

    var body: some View {
        List {
            Section {
                SamaeTabHero(icon: "bolt.fill", tint: .pink,
                             title: L("JinSB Native Runtime"),
                             detail: L("Opt-in native SpringBoard hooks from JinSB 1.0.13"))
            }
            .samaeBannerRow()

            if model.isJinSBNativeMode {
                Section {
                    ToolRow(icon: "checkmark.shield.fill", tint: .orange,
                            title: L("Native mode is active"),
                            detail: L("Samae's Terminus engine is released for this run. Atria, MilkyWay, DuoMirror, 2nd, NetHUD and the other JinSB tweaks live in the native panel."))
                    Button {
                        showRuntime = true
                    } label: {
                        Label(L("Open JinSB Native Runtime"), systemImage: "bolt.fill")
                    }
                } header: {
                    Text(L("Active"))
                } footer: {
                    Text(L("Stop Samae from the app switcher to remove the native hooks. Reopening Samae starts in normal mode with Samae's own Terminus route."))
                }
                .themedCard()
            }

            Section {
                Button {
                    confirmStart = true
                } label: {
                    HStack(spacing: 8) {
                        if preparing { ProgressView() }
                        Label(L("Start Native Hook Runtime"), systemImage: "bolt.fill")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(SamaeActionStyle(prominent: true))
                .disabled(!supported || preparing || model.isJinSBNativeMode)
            } header: {
                Text(L("Native mode"))
            } footer: {
                if supported {
                    Text(L("This stops Samae's Terminus engine and its SpringBoard sessions before JinSB's own kernel engine and hook channel start. Samae's Terminus tools stay disabled for this app run. Wait for the kernel session to close; then use the JinSB panel's Inject button."))
                } else {
                    Text(L("JinSB 1.0.13 supports iOS 27.0–27.2.1. This build does not have a JinSB target."))
                }
            }
            .themedCard()

            Section {
                Label(L("Experimental: native hook injection can freeze or restart SpringBoard if it fails. Keep Samae running; do not use Samae's respring while native tweaks are active."), systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Label(L("Signing: the IPA must keep the arm64e slice. A signer that converts it to plain arm64 cannot run the native runtime."), systemImage: "signature")
                    .foregroundStyle(.secondary)
                Label(L("Included from JinSB 1.0.13 with permission: native hook runtime, MilkyWay, Atria, DuoMirror, Dock5, Cylinder, NetHUD and 2nd."), systemImage: "shippingbox.fill")
                    .foregroundStyle(.secondary)
            } header: {
                Text(L("Important"))
            }
            .themedCard()
        }
        .navigationTitle(L("JinSB Native"))
        .themedScreenBackground(themeID)
        .disabled(preparing)
        .fullScreenCover(isPresented: $showRuntime, onDismiss: {
            model.leaveJinSBNativeModeIfIdle()
        }) {
            JinSBNativeHostView()
        }
        .alert(L("Start JinSB native mode?"), isPresented: $confirmStart) {
            Button(L("Start"), role: .destructive) {
                preparing = true
                Task {
                    await model.enterJinSBNativeMode()
                    preparing = false
                    showRuntime = true
                }
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("Samae releases its Terminus kernel session first. JinSB then opens its own engine and installs SpringBoard hooks. This is experimental and stays active until Samae is closed."))
        }
        .onAppear {
            if model.isJinSBNativeMode { SamaeJinSBNativePrepare() }
        }
    }
}
