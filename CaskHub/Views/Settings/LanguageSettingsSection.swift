//
//  LanguageSettingsSection.swift
//  CaskHub
//
//  Created by Ali Elsokary on 19/12/2026.
//

import SwiftUI

struct RelaunchAction: Equatable {
    let perform: @MainActor () -> Void

    @MainActor func callAsFunction() { perform() }

    // ponytail: one relaunch action per app, so every instance counts as equal and never invalidates views.
    static func == (lhs: Self, rhs: Self) -> Bool { true }
}

extension EnvironmentValues {
    @Entry var requestRelaunch = RelaunchAction {}
}

struct LanguageSettingsSection: View {
    @State private var model = AppLanguageSettingsModel()
    @Environment(\.requestRelaunch) private var requestRelaunch
    @Environment(\.catalogTextScale) private var textScale
    private var typography: CHType.Settings { CHType.Settings(scale: textScale) }

    var body: some View {
        Section {
            LabeledContent {
                HStack(spacing: 10) {
                    if model.pendingLanguageName != nil {
                        Button("Restart") { requestRelaunch() }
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
            } label: {
                Text("App language")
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
