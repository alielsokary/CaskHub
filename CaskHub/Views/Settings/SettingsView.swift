//
//  SettingsView.swift
//  CaskHub
//
//  Created by Ali Elsokary on 21/02/2026.
//

import AppKit
import SwiftUI

enum SettingsSection: Hashable {
    case general
    case appearance
    case homebrew
    case privacy
    case updates
    case about
}

struct SettingsView: View {
    @Binding var selection: SettingsSection
    @AppStorage(CatalogTextSize.storageKey) private var textSize: CatalogTextSize = .standard

    var body: some View {
        TabView(selection: $selection) {
            GeneralSettingsView()
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }
                .tag(SettingsSection.general)
            AppearanceSettingsView()
                .tabItem {
                    Label("Appearance", systemImage: "paintbrush")
                }
                .tag(SettingsSection.appearance)
            HomebrewSettingsView()
                .tabItem {
                    Label("Homebrew", systemImage: "shippingbox")
                }
                .tag(SettingsSection.homebrew)
            PrivacySettingsView()
                .tabItem {
                    Label("Privacy", systemImage: "hand.raised")
                }
                .tag(SettingsSection.privacy)
            UpdateSettingsView()
                .tabItem {
                    Label("Updates", systemImage: "arrow.triangle.2.circlepath")
                }
                .tag(SettingsSection.updates)
            AboutSettingsView()
                .tabItem {
                    Label("About", systemImage: "info.circle")
                }
                .tag(SettingsSection.about)
        }
        .frame(width: 650, height: 560)
        .font(CHType.Settings(scale: textSize.scale).defaultFont)
        .environment(\.catalogTextScale, textSize.scale)
    }
}

struct GeneralSettingsView: View {
    @Environment(LocalHomebrewService.self) private var localHomebrew
    @State private var settingsModel = GeneralSettingsModel()
    @State private var fullDiskAccess = FullDiskAccessPermission.Status.unknown
    @State private var touchIDModel = AdministratorPasswordSettingsModel()
    @AppStorage(SidebarView.showAdoptKey) private var showAdoptApps = true
    @AppStorage(SidebarView.showTapsKey) private var showTaps = true
    @AppStorage(ContentView.showExternallyManagedAppsKey) private var showExternallyManagedApps = true
    @Environment(\.catalogTextScale) private var textScale
    private var typography: CHType.Settings { CHType.Settings(scale: textScale) }

    var body: some View {
        Form {
            Section {
                Toggle(
                    "Launch CaskHub at login",
                    isOn: Binding(
                        get: { settingsModel.launchAtLogin },
                        set: { settingsModel.setLaunchAtLogin($0) }
                    )
                )
            } header: {
                Text("Startup").font(typography.sectionTitle)
            }
            LanguageSettingsSection()
            Section {
                Toggle(isOn: $showAdoptApps) {
                    Text("Show Adopt Apps")
                    hint(Text("Adopt Apps lists installed apps that Homebrew can start managing for you."))
                }
                Toggle(isOn: $showTaps) {
                    Text("Show Taps")
                    hint(Text("Taps lists the third-party Homebrew taps you added and their casks."))
                }
            } header: {
                Text("Sidebar").font(typography.sectionTitle)
            }
            Section {
                Toggle("Show apps managed outside Homebrew", isOn: $showExternallyManagedApps)
                    .toggleStyle(.switch)
            } header: {
                Text("Installed").font(typography.sectionTitle)
            } footer: {
                hint(Text("Show installed apps available in Homebrew but managed elsewhere."))
            }
            Section {
                Toggle(isOn: Binding(
                    get: { localHomebrew.zapOnUninstall },
                    set: { localHomebrew.setZapOnUninstall($0) }
                )) {
                    Text(.settingsUninstallRemoveAppData)
                }
            } header: {
                Text(.settingsUninstallTitle).font(typography.sectionTitle)
            } footer: {
                hint(Text(.settingsUninstallDescription))
            }
            AdministratorPasswordSettingsSection(model: touchIDModel)
            Section {
                LabeledContent {
                    HStack(spacing: 10) {
                        permissionBadge(settingsModel.appManagement)
                        if settingsModel.appManagement != .granted {
                            Button("Open System Settings") {
                                settingsModel.openAppManagementSettings()
                            }
                        }
                    }
                } label: {
                    Text("App Management")
                    hint(Text(.settingsAppManagementDescription))
                }
                LabeledContent {
                    HStack(spacing: 10) {
                        permissionBadge(fullDiskAccess)
                        if fullDiskAccess != .granted {
                            Button("Open System Settings") {
                                FullDiskAccessPermission.openSystemSettings()
                            }
                        }
                    }
                } label: {
                    Text("Full Disk Access")
                    hint(Text(.settingsFullDiskAccessDescription))
                }
            } header: {
                Text("Permissions").font(typography.sectionTitle)
            }
        }
        .formStyle(.grouped)
        .padding()
        .task { await refreshPermissions() }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) { _ in
            // Re-probe when the user comes back from System Settings.
            Task { await refreshPermissions() }
        }
    }

    private func refreshPermissions() async {
        fullDiskAccess = localHomebrew.fullDiskAccessProbe()
        await settingsModel.refreshAppManagement()
        await touchIDModel.refresh()
    }

    @ViewBuilder
    private func permissionBadge(_ status: AppManagementPermission.Status) -> some View {
        switch status {
        case .granted:
            badge("Granted", icon: "checkmark.circle.fill", tint: .green)
        case .denied:
            badge("Not Granted", icon: "xmark.circle.fill", tint: .secondary)
        case .unknown:
            badge("Unknown", icon: "questionmark.circle", tint: .secondary)
        }
    }

    private func badge(_ title: LocalizedStringKey, icon: String, tint: some ShapeStyle) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
            Text(title)
        }
        .foregroundStyle(tint)
    }

    private func hint(_ text: Text) -> Text {
        text.font(typography.footnote).foregroundStyle(.secondary)
    }
}

struct HomebrewSettingsView: View {
    @Environment(LocalHomebrewService.self) private var localHomebrew

    var body: some View {
        HomebrewSettingsContent(localHomebrew: localHomebrew)
    }
}

private struct HomebrewSettingsContent: View {
    let localHomebrew: LocalHomebrewService
    @State private var locationModel: HomebrewLocationSettingsModel
    @Environment(\.catalogTextScale) private var textScale
    private var typography: CHType.Settings { CHType.Settings(scale: textScale) }

    init(localHomebrew: LocalHomebrewService) {
        self.localHomebrew = localHomebrew
        _locationModel = State(initialValue: HomebrewLocationSettingsModel(
            settings: localHomebrew
        ))
    }

    var body: some View {
        @Bindable var locationModel = locationModel
        Form {
            Section {
                LabeledContent("Homebrew") {
                    if let version = localHomebrew.brewVersion {
                        Label("Installed (\(version))", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        HStack(spacing: 10) {
                            Label("Not Found", systemImage: "xmark.circle.fill")
                                .foregroundStyle(.red)
                            Button("Go to brew.sh") {
                                NSWorkspace.shared.open(URL(string: "https://brew.sh")!)
                            }
                        }
                    }
                }
                LabeledContent(
                    "Architecture",
                    value: HomebrewLocator.isAppleSilicon ? "Apple Silicon" : "Intel"
                )
            } header: {
                Text("Status").font(typography.sectionTitle)
            }
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Homebrew Location", selection: $locationModel.selection) {
                        locationOption(.appleSilicon, title: "Apple Silicon Mac")
                            .tag(HomebrewLocationChoice.appleSilicon)
                        locationOption(.intel, title: "Intel Mac")
                            .tag(HomebrewLocationChoice.intel)
                        locationOption(.custom, title: "Custom brew path")
                            .tag(HomebrewLocationChoice.custom)
                    }
                    .labelsHidden()
                    .pickerStyle(.radioGroup)
                    .onChange(of: locationModel.selection) { _, choice in
                        Task { await locationModel.applyChoice(choice) }
                    }

                    HStack(spacing: 10) {
                        TextField(
                            "",
                            text: $locationModel.customPathField,
                            prompt: Text("Homebrew path")
                        )
                        .labelsHidden()
                        .accessibilityLabel("Custom brew path")
                        .font(.body.monospaced())
                        .multilineTextAlignment(.leading)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: .infinity)
                        .layoutPriority(1)
                        .onSubmit {
                            Task { await locationModel.applyTypedPath() }
                        }
                        .onChange(of: locationModel.customPathField) {
                            locationModel.validateCustomPath()
                        }

                        Button("Choose…") { chooseCustomPrefix() }
                            .fixedSize()
                    }
                    .disabled(locationModel.selection != .custom)

                    if locationModel.invalidSelection {
                        Label(
                            "Currently selected brew path is invalid",
                            systemImage: "xmark.circle.fill"
                        )
                        .foregroundStyle(.red)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ApplicationDirectorySettingsRow(localHomebrew: localHomebrew)
            } header: {
                Text("Paths").font(typography.sectionTitle)
            }
            Section {
                LabeledContent("Installed Casks", value: "\(localHomebrew.installedCaskCount)")
                LabeledContent(
                    "Last Scan",
                    value: localHomebrew.lastRefresh?.formatted(date: .abbreviated, time: .shortened)
                        ?? String(localized: "Never")
                )
            } header: {
                Text("Library").font(typography.sectionTitle)
            }
        }
        .formStyle(.grouped)
        .padding()
        .contentShape(Rectangle())
        .onTapGesture { NSApp.keyWindow?.makeFirstResponder(nil) }
        .onAppear { locationModel.synchronize() }
        .onChange(of: localHomebrew.customBrewPrefix) {
            locationModel.synchronize()
        }
    }

    private func locationOption(
        _ choice: HomebrewLocationChoice,
        title: LocalizedStringKey
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(title)
                if locationModel.selection == choice {
                    Image(systemName: locationModel.invalidSelection
                          ? "xmark.circle.fill"
                          : "checkmark.circle.fill")
                        .foregroundStyle(locationModel.invalidSelection ? .red : .green)
                        .accessibilityHidden(true)
                }
            }
            if let path = choice.brewBinaryPath {
                Text(path)
                    .font(typography.calloutMono)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
    }

    private func chooseCustomPrefix() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.message = String(
            localized: "Select the brew binary or the Homebrew installation folder"
        )
        let response = CrashReporter.withHangTrackingPaused { panel.runModal() }
        guard response == .OK, let url = panel.url else { return }
        Task { await locationModel.applySelection(url) }
    }
}

#Preview {
    SettingsView(selection: .constant(.general))
        .environment(UpdaterService())
        .environment(LocalHomebrewService())
}
