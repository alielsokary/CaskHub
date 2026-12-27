//
//  SettingsTextSizeTests.swift
//  CaskHubTests
//
//  Created by Ali Elsokary on 19/12/2026.
//

@testable import CaskHub
import SwiftUI
import XCTest

final class SettingsTextSizeTests: XCTestCase {
    @MainActor
    func test_settings_text_follows_the_stored_text_size() {
        let stored = UserDefaults.standard.string(forKey: CatalogTextSize.storageKey)
        defer { UserDefaults.standard.set(stored, forKey: CatalogTextSize.storageKey) }
        let standard = settingsContentHeight(at: .standard)
        XCTAssertGreaterThan(standard, 0, "settings form scroll content not found")
        XCTAssertGreaterThan(settingsContentHeight(at: .largest), standard)
    }

    @MainActor
    private func settingsContentHeight(at size: CatalogTextSize) -> CGFloat {
        UserDefaults.standard.set(size.rawValue, forKey: CatalogTextSize.storageKey)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 650, height: 560),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: SettingsView(selection: .constant(.privacy))
                .environment(UpdaterService())
                .environment(LocalHomebrewService())
        )
        window.contentView?.layoutSubtreeIfNeeded()
        defer { window.close() }
        return window.contentView.flatMap(firstScrollView)?.documentView?.frame.height ?? 0
    }

    private func firstScrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        return view.subviews.lazy.compactMap { self.firstScrollView(in: $0) }.first
    }
}
