//
//  PrivacySettingsView.swift
//  CaskHub
//
//  Created by Ali Elsokary on 04/10/2026.
//

import SwiftUI

struct PrivacySettingsView: View {
    @AppStorage(Analytics.enabledKey) private var analyticsEnabled = true
    @AppStorage(CrashReporter.enabledKey) private var crashReportingEnabled = true
    @Environment(\.catalogTextScale) private var textScale
    private var typography: CHType.Settings { CHType.Settings(scale: textScale) }

    var body: some View {
        Form {
            Section {
                Toggle("Share anonymous usage analytics", isOn: $analyticsEnabled)
            } header: {
                Text("Usage Analytics").font(typography.sectionTitle)
            } footer: {
                Text(.settingsPrivacyUsageAnalytics)
                    .font(typography.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Share crash reports", isOn: $crashReportingEnabled)
            } header: {
                Text("Crash Reports").font(typography.sectionTitle)
            } footer: {
                Text(.settingsPrivacyCrashReports)
                    .font(typography.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
        .applyingPrivacyChanges(analytics: analyticsEnabled, crashReports: crashReportingEnabled)
    }
}

extension View {
    func applyingPrivacyChanges(analytics: Bool, crashReports: Bool) -> some View {
        onChange(of: analytics) { _, isOn in
            Analytics.refresh()
            if isOn { Analytics.analyticsReEnabled() }
        }
        .onChange(of: crashReports) { _, _ in
            CrashReporter.refresh()
        }
    }
}
