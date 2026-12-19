//
//  AboutSettingsView.swift
//  CaskHub
//
//  Created by Ali Elsokary on 19/12/2026.
//

import AppKit
import SwiftUI

struct AboutSettingsView: View {
    @Environment(\.catalogTextScale) private var textScale
    private var typography: CHType.Settings { CHType.Settings(scale: textScale) }
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return String(localized: "Version \(short) (\(build))")
    }

    var body: some View {
        VStack(spacing: 8) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)

            Text("CaskHub")
                .font(typography.title2.bold())

            Text(version)
                .font(typography.callout)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)

            Text("Made with ❤️ by Ali Elsokary")
                .font(typography.callout)
                .padding(.top, 4)

            Link("github.com/alielsokary/CaskHub", destination: CaskHubLinks.repository)
                .font(typography.callout)

            Spacer()

            VStack(alignment: .leading, spacing: 8) {
                Text("Support & community")
                    .font(typography.headline)
                    .padding(.horizontal, 10)

                GroupBox {
                    VStack(spacing: 0) {
                        supportLink(
                            "Report a bug",
                            subtitle: "Help make CaskHub better.",
                            symbol: "ladybug",
                            service: "GitHub Issues",
                            destination: CaskHubLinks.issues
                        )

                        Divider()
                            .padding(.horizontal, 4)

                        supportLink(
                            "Ask a question or share an idea",
                            subtitle: "Start a conversation with the community.",
                            symbol: "bubble.left.and.bubble.right",
                            service: "GitHub Discussions",
                            destination: CaskHubLinks.discussions
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.bottom, 12)

            Text("© 2026 Ali Elsokary. All rights reserved.")
                .font(typography.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private func supportLink(
        _ title: LocalizedStringKey,
        subtitle: LocalizedStringKey,
        symbol: String,
        service: LocalizedStringKey,
        destination: URL
    ) -> some View {
        Link(destination: destination) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(typography.title2)
                    .foregroundStyle(.secondary)
                    .frame(width: 24)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                    Text(subtitle)
                        .font(typography.callout)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 12)

                Text(service)
                    .font(typography.callout)
                    .foregroundStyle(.secondary)

                Image(systemName: "arrow.up.forward")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}
