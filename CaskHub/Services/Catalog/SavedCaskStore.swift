//
//  SavedCaskStore.swift
//  CaskHub
//
//  Created by Ali Elsokary on 18/12/2026.
//

import Foundation
import Observation

/// Casks the user saved to come back to, by reference, mapped to when they saved them; independent of install state.
@MainActor
@Observable
final class SavedCaskStore {
    private(set) var savedDates: [String: Date]

    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "savedCaskReferences"

    init(defaults: UserDefaults) {
        self.defaults = defaults
        let stored = defaults.object(forKey: Self.key)
        // Pre-release builds stored a plain reference list without dates.
        savedDates = stored as? [String: Date]
            ?? Dictionary((stored as? [String] ?? []).map { ($0, Date.distantPast) }) { first, _ in first }
    }

    func isSaved(_ reference: String) -> Bool {
        savedDates[reference] != nil
    }

    func setSaved(_ reference: String, _ saved: Bool) {
        savedDates[reference] = saved ? .now : nil
        defaults.set(savedDates, forKey: Self.key)
    }
}
