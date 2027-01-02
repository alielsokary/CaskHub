//
//  CaskCatalogViewModel.swift
//  CaskHub
//
//  Created by Ali Elsokary on 20/02/2026.
//

import Foundation
import Observation

nonisolated struct BrowseSection: Identifiable, Sendable {
    let title: String
    let destination: SidebarSelection
    let casks: [Cask]

    var id: String {
        destination.id
    }
}

enum SortOption: String, CaseIterable, Identifiable {
    case mostPopular = "Most Popular"
    case nameAZ = "Name (A→Z)"
    case nameZA = "Name (Z→A)"
    case recentlyInstalled = "Recently Installed"
    case recentlySaved = "Recently Saved"
    case newest = "Newest"
    case oldest = "Oldest"

    var id: String {
        rawValue
    }

    /// Localized label for display. `rawValue` stays language-independent so `id`
    /// remains stable.
    var title: String {
        switch self {
        case .mostPopular: return String(localized: "Most Popular")
        case .nameAZ: return String(localized: "Name (A→Z)")
        case .nameZA: return String(localized: "Name (Z→A)")
        case .recentlyInstalled: return String(localized: "Recently Installed")
        case .recentlySaved: return String(localized: "Recently Saved")
        case .newest: return String(localized: "Newest")
        case .oldest: return String(localized: "Oldest")
        }
    }

    static let standard: [SortOption] = [.mostPopular, .nameAZ, .nameZA]
    static let installed: [SortOption] = [.recentlyInstalled] + standard
    static let saved: [SortOption] = [.recentlySaved] + standard
}

@MainActor
@Observable
final class CaskCatalogViewModel {
    private(set) var catalog = CatalogPartition([], tapCasks: []) {
        didSet { catalogRevision &+= 1 }
    }
    var casks: [Cask] {
        catalog.browsable
    }
    var retiredCasks: [Cask] {
        catalog.retired
    }

    func catalogCask(for reference: String) -> Cask? {
        catalog.byReference[reference]
    }
    private(set) var isLoading = false
    private(set) var isRefreshingUpdates = false
    private(set) var errorMessage: String?
    private(set) var updatesRefreshError: String?
    var analyticsByPeriod: [AnalyticsPeriod: [String: Int]] = [:] {
        didSet { analyticsRevision &+= 1 }
    }
    /// Download counts only feed popularity sorts, so they never rebuild the library or category data.
    private(set) var analyticsRevision = 0
    private(set) var analyticsPeriod: AnalyticsPeriod = .days365
    private var analyticsRequestID = UUID()
    private(set) var catalogRevision = 0
    var searchText = "" {
        didSet { scheduleSearchApply() }
    }
    /// Projection reads this; `searchText` stays instant for the field echo.
    private(set) var appliedSearchText = "" {
        didSet { if oldValue != appliedSearchText { resetReveal() } }
    }
    static let revealChunk = 200
    private(set) var revealedCount = revealChunk

    func revealMore() {
        revealedCount += Self.revealChunk
    }

    private func resetReveal() {
        revealedCount = Self.revealChunk
    }
    @ObservationIgnored var searchDebounceInterval: Duration = .milliseconds(200)
    @ObservationIgnored private var searchDebounceTask: Task<Void, Never>?

    /// Read through `currentDerived`, which schedules the off-main rebuild when inputs moved on.
    var derived = CatalogDerivedData.empty
    @ObservationIgnored var requestedDerivedKey: CatalogDerivedKey?
    @ObservationIgnored var derivedTask: Task<Void, Never>?
    @ObservationIgnored let filteredCache =
        BoundedMemoizedValues<FilteredCatalogCacheKey, [Cask]>(capacity: 16)
    @ObservationIgnored let externallyManagedCache =
        BoundedMemoizedValues<FilteredCatalogCacheKey, [Cask]>(capacity: 1)
    @ObservationIgnored let categoryMappingsCache =
        BoundedMemoizedValues<CategoryPresentationCacheKey, [String: TokenCategoryMapping]>(capacity: 1)

    private static let periodKey = "analyticsPeriod"
    private static let windowKey = "recentlyAddedWindow"

    var downloadCounts: [String: Int] {
        guard selectedSidebar == .discover(.topCharts) else {
            return analyticsByPeriod[.days365] ?? [:]
        }
        // Never label annual data as a shorter period while that period loads or fails.
        return analyticsByPeriod[analyticsPeriod] ?? [:]
    }

    var sortOption: SortOption = .mostPopular {
        didSet { if oldValue != sortOption { resetReveal() } }
    }
    var selectedSidebar: SidebarSelection = .discover(.browse) {
        didSet {
            guard oldValue != selectedSidebar else { return }
            searchText = ""
            resetReveal()
            switch selectedSidebar {
            case .library(.installed):
                sortOption = .recentlyInstalled
            case .library(.saved):
                sortOption = .recentlySaved
            case .library(.updates), .library(.adopt), .library(.taps), .tap:
                sortOption = .nameAZ
            case .discover(.recentlyAdded):
                sortOption = .newest
            default:
                if !SortOption.standard.contains(sortOption) {
                    sortOption = .mostPopular
                }
            }
        }
    }

    private(set) var recentlyAddedWindow: RecentlyAddedWindow = .days30

    private let apiClient: BrewAPIClientProtocol
    let categoryService: CategoryService
    let recentlyAdded: RecentlyAddedService
    let localHomebrew: LocalHomebrewService
    private let defaults: UserDefaults

    init(
        apiClient: BrewAPIClientProtocol,
        categoryService: CategoryService,
        recentlyAdded: RecentlyAddedService,
        localHomebrew: LocalHomebrewService,
        defaults: UserDefaults = .standard
    ) {
        self.apiClient = apiClient
        self.categoryService = categoryService
        self.recentlyAdded = recentlyAdded
        self.localHomebrew = localHomebrew
        self.defaults = defaults

        if let raw = defaults.string(forKey: Self.periodKey),
           let period = AnalyticsPeriod(rawValue: raw) {
            analyticsPeriod = period
        }
        if let window = RecentlyAddedWindow(rawValue: defaults.integer(forKey: Self.windowKey)) {
            recentlyAddedWindow = window
        }
    }

    // MARK: - Data Fetching

    var lastLoadedAt: Date?

    func load() async {
        lastLoadedAt = .now
        updatesRefreshError = nil
        await performLoad(includeOutdated: true, updateBackgroundTaps: true)
    }

    func performLoad(includeOutdated: Bool, updateBackgroundTaps: Bool) async {
        async let catalogFetch: Void = fetchCasks()
        async let local: Void = localHomebrew.refresh()
        async let homebrewOutdated: Void = includeOutdated ? localHomebrew.refreshHomebrewOutdated() : ()
        async let categories: Void = categoryService.refreshFromRemote()
        async let addedDates: Void = recentlyAdded.refreshFromRemote()
        async let taps: Void = localHomebrew.refreshTaps()
        async let tapCategories: Void = categoryService.refreshTapsFromRemote()
        _ = await (catalogFetch, local, homebrewOutdated, categories, addedDates, taps, tapCategories)
        let enriched = categoryService.addingAppIdentities(to: catalog.all)
        if enriched != catalog.all {
            catalog = CatalogPartition(enriched, tapCasks: catalog.tapCasks)
            await localHomebrew.updatePackageCatalog(catalog.all)
        }
        applyTapIndex()
        if updateBackgroundTaps {
            await updateTaps(maxAge: Self.tapUpdateInterval)
        }
    }

    static let tapUpdateInterval: TimeInterval = 3 * 3600

    func refreshTaps() async {
        await localHomebrew.refreshTaps()
        applyTapIndex()
    }

    /// `maxAge: 0` is the Taps page's Refresh button.
    func updateTaps(maxAge: TimeInterval) async {
        await localHomebrew.updateTapsIfStale(now: .now, maxAge: maxAge)
        applyTapIndex()
    }

    func applyTapIndex() {
        let tapCasks = localHomebrew.tapIndex.casks
        guard tapCasks != catalog.tapCasks else { return }
        catalog = CatalogPartition(catalog.all, tapCasks: tapCasks)
    }

    func refreshIfStale(maxAge: TimeInterval = 3600) async {
        guard let lastLoadedAt,
              Date.now.timeIntervalSince(lastLoadedAt) >= maxAge
        else { return }
        await load()
    }

    func fetchCasks() async {
        // A background refresh keeps showing the catalog it already has.
        isLoading = casks.isEmpty
        errorMessage = nil
        let span = CrashReporter.span(name: "catalog.fetch", operation: "http")

        do {
            async let caskRequest = apiClient.fetchAllCasks()
            async let analyticsRequest = apiClient.fetchAnalytics(period: .days365)

            let allCasks = try await caskRequest
            await categoryService.loadBundledCategoriesAsync()
            catalog = CatalogPartition(categoryService.addingAppIdentities(to: allCasks), tapCasks: localHomebrew.tapIndex.casks)
            await localHomebrew.updatePackageCatalog(catalog.all)

            if let analytics = try? await analyticsRequest {
                analyticsByPeriod[.days365] = Self.countsByToken(from: analytics)
            }
            span.finish()
        } catch {
            if casks.isEmpty { errorMessage = error.localizedDescription }
            span.finish(error: error)
            CrashReporter.capture(error)
        }

        isLoading = false
    }

    func selectRecentlyAddedWindow(_ window: RecentlyAddedWindow) {
        recentlyAddedWindow = window
        defaults.set(window.rawValue, forKey: Self.windowKey)
    }

    func selectAnalyticsPeriod(_ period: AnalyticsPeriod) async {
        if analyticsByPeriod[period] != nil {
            commitAnalyticsPeriod(period)
            return
        }

        let requestID = UUID()
        analyticsRequestID = requestID
        do {
            let analytics = try await apiClient.fetchAnalytics(period: period)
            analyticsByPeriod[period] = Self.countsByToken(from: analytics)
            guard analyticsRequestID == requestID else { return }
            commitAnalyticsPeriod(period)
        } catch {
            guard analyticsRequestID == requestID else { return }
            let fallback = analyticsByPeriod[analyticsPeriod] != nil ? analyticsPeriod : .days365
            commitAnalyticsPeriod(fallback)
        }
    }

    private func commitAnalyticsPeriod(_ period: AnalyticsPeriod) {
        analyticsPeriod = period
        defaults.set(period.rawValue, forKey: Self.periodKey)
    }

    private static func countsByToken(from analytics: CaskAnalyticsResponse) -> [String: Int] {
        Dictionary(
            analytics.items.map { ($0.cask, $0.downloadCount) },
            uniquingKeysWith: max
        )
    }

    private func scheduleSearchApply() {
        searchDebounceTask?.cancel()
        // Clearing applies instantly; only typing debounces.
        guard !searchText.isEmpty, searchDebounceInterval > .zero else {
            appliedSearchText = searchText
            return
        }
        searchDebounceTask = Task { [interval = searchDebounceInterval] in
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled else { return }
            appliedSearchText = searchText
        }
    }

    // ponytail: en_US pin keeps the K/M suffixes stable across locales
    private static let downloadsStyle = IntegerFormatStyle<Int>.number
        .notation(.compactName)
        .locale(Locale(identifier: "en_US"))

    func formattedDownloads(for reference: String) -> String? {
        guard let count = downloadCounts[reference], count > 0 else { return nil }
        return count.formatted(Self.downloadsStyle)
    }
}

extension CaskCatalogViewModel {
    func refreshUpdates(now: Date = .now) async {
        guard !isRefreshingUpdates else { return }
        isRefreshingUpdates = true
        defer { isRefreshingUpdates = false }
        updatesRefreshError = nil
        if casks.isEmpty { isLoading = true }
        let metadataUpdated: Bool
        do {
            try await localHomebrew.updateHomebrewMetadata(now: now)
            metadataUpdated = true
        } catch is CancellationError {
            if casks.isEmpty { isLoading = false }
            return
        } catch HomebrewMetadataUpdateError.operationInProgress {
            updatesRefreshError = HomebrewMetadataUpdateError.operationInProgress.errorDescription
            if casks.isEmpty { isLoading = false }
            return
        } catch {
            updatesRefreshError = error.localizedDescription
            metadataUpdated = false
        }
        lastLoadedAt = now
        await performLoad(includeOutdated: metadataUpdated, updateBackgroundTaps: false)
    }

    func dismissUpdatesRefreshError() {
        updatesRefreshError = nil
    }
}
