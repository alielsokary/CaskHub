//
//  UpdateSettingsView.swift
//  CaskHub
//
//  Created by Ali Elsokary on 02/08/2026.
//

import SwiftUI

struct UpdateSettingsView: View {
    @Environment(UpdaterService.self) private var updater
    @Environment(\.catalogTextScale) private var textScale
    private var typography: CHType.Settings { CHType.Settings(scale: textScale) }

    var body: some View {
        @Bindable var updater = updater
        Form {
            Section {
                Toggle(
                    "Automatically check for updates",
                    isOn: $updater.automaticallyChecksForUpdates
                )

                Text(.settingsUpdatesAutomaticChecks)
                .font(typography.callout)
                .foregroundStyle(.secondary)
            } header: {
                Text("Automatic Updates").font(typography.sectionTitle)
            }

            Section {
                HStack {
                    Text(lastCheckDescription)
                        .font(typography.callout)
                        .foregroundStyle(.secondary)

                    Spacer()

                    if updater.isCheckingForUpdates {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                                .accessibilityHidden(true)

                            Text("Checking…")
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Checking for updates")
                    } else {
                        Button("Check Now") {
                            updater.checkForUpdates()
                        }
                        .disabled(!updater.canCheckForUpdates)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var lastCheckDescription: String {
        guard let date = updater.lastUpdateCheckDate else {
            return "Last checked: Never"
        }
        return "Last checked: \(date.formatted(date: .abbreviated, time: .shortened))"
    }
}
