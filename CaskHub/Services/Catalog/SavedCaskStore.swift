//
//  SavedCaskStore.swift
//  CaskHub
//
//  Created by Ali Elsokary on 18/12/2026.
//

import Foundation
import Observation

/// References of the casks the user saved to come back to; independent of install state.
@MainActor
@Observable
final class SavedCaskStore {
    private(set) var references: Set<String>

    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "savedCaskReferences"

    init(defaults: UserDefaults) {
        self.defaults = defaults
        references = Set(defaults.stringArray(forKey: Self.key) ?? [])
    }

    func setSaved(_ reference: String, _ saved: Bool) {
        if saved {
            references.insert(reference)
        } else {
            references.remove(reference)
        }
        defaults.set(references.sorted(), forKey: Self.key)
    }
}
