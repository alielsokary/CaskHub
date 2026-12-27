//
//  LanguageSettingsSection.swift
//  CaskHub
//
//  Created by Ali Elsokary on 19/12/2026.
//

import SwiftUI

extension EnvironmentValues {
    @Entry var terminationCoordinator: ApplicationTerminationCoordinator?
}

struct LanguageSettingsSection: View {
    @State private var model = AppLanguageSettingsModel()
    @Environment(\.terminationCoordinator) private var terminationCoordinator
    @Environment(\.settingsTypography) private var typography

    var body: some View {
        Section {
            LabeledContent("App language") {
                HStack(spacing: 10) {
                    if model.pendingLanguageName != nil {
                        Button("Restart") { terminationCoordinator?.requestRelaunch() }
                    }
                    Picker("App language", selection: Binding(get: { model.selection }, set: { model.select($0) })) {
                        Text("System Default").tag(String?.none)
                        Divider()
                        ForEach(model.languages) { language in
                            Text(verbatim: language.name).tag(String?.some(language.code))
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
        } header: {
            Text("Language").font(typography.sectionTitle)
        } footer: {
            (model.pendingLanguageName.map { Text("Restart CaskHub to use \($0).") }
                ?? Text("CaskHub restarts to switch languages."))
                .font(typography.footnote)
                .foregroundStyle(.secondary)
        }
    }
}
