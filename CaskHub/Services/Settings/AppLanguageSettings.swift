//
//  AppLanguageSettings.swift
//  CaskHub
//
//  Created by Ali Elsokary on 19/12/2026.
//

import Foundation
import Observation

nonisolated struct AppLanguage: Hashable, Identifiable, Sendable {
    let code: String
    let name: String
    var id: String { code }
}

@MainActor
@Observable
final class AppLanguageSettingsModel {
    /// The key System Settings writes for a per-app language, so both stay in sync.
    nonisolated static let preferenceKey = "AppleLanguages"
    static let launchLanguage = Bundle.main.preferredLocalizations.first ?? "en"

    let languages: [AppLanguage]
    private(set) var selection: String?
    private(set) var pendingLanguageName: String?

    private let defaults: UserDefaults
    private let domain: String
    private let localizations: [String]
    private let systemLanguages: [String]
    private let runningLanguage: String

    init(
        defaults: UserDefaults,
        domain: String,
        localizations: [String],
        systemLanguages: [String],
        runningLanguage: String
    ) {
        self.defaults = defaults
        self.domain = domain
        self.localizations = localizations.filter { $0 != "Base" }
        self.systemLanguages = systemLanguages
        self.runningLanguage = runningLanguage
        languages = self.localizations
            .map { AppLanguage(code: $0, name: Self.nativeName(of: $0)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        // System Settings stores region-qualified lists, so match them like the bundle does.
        selection = (defaults.persistentDomain(forName: domain)?[Self.preferenceKey] as? [String]).flatMap {
            Bundle.preferredLocalizations(from: self.localizations, forPreferences: $0).first
        }
        updatePendingLanguage()
    }

    convenience init() {
        self.init(
            defaults: .standard,
            domain: Bundle.main.bundleIdentifier ?? "com.mag.caskhub",
            localizations: Bundle.main.localizations,
            systemLanguages: Self.systemLanguages(),
            runningLanguage: Self.launchLanguage
        )
    }

    static func systemLanguages() -> [String] {
        UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?[preferenceKey] as? [String] ?? []
    }

    func select(_ code: String?) {
        if let code {
            defaults.set([code], forKey: Self.preferenceKey)
        } else {
            defaults.removeObject(forKey: Self.preferenceKey)
        }
        selection = code
        updatePendingLanguage()
    }

    private func updatePendingLanguage() {
        let effective = selection
            ?? Bundle.preferredLocalizations(from: localizations, forPreferences: systemLanguages).first
            ?? "en"
        pendingLanguageName = effective == runningLanguage ? nil : Self.nativeName(of: effective)
    }

    private static func nativeName(of code: String) -> String {
        let locale = Locale(identifier: code)
        return locale.localizedString(forIdentifier: code)?.capitalized(with: locale) ?? code
    }
}
