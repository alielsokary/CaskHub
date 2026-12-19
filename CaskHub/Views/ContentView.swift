//
//  ContentView.swift
//  CaskHub
//
//  Created by Ali Elsokary on 08/02/2026.
//

import SwiftUI

enum ViewMode: String {
    case grid, list
}

struct ContentView: View {
    static let showExternallyManagedAppsKey = "showExternallyManagedApps"

    @Bindable var viewModel: CaskCatalogViewModel
    @Environment(ImageCacheService.self) private var imageCache
    @Environment(CategoryService.self) private var categoryService
    @Environment(LocalHomebrewService.self) var localHomebrew
    @Environment(MaintenanceViewModel.self) private var maintenance
    @AppStorage(CatalogTextSize.storageKey) private var catalogTextSize: CatalogTextSize = .standard
    @AppStorage("viewMode") var viewMode: ViewMode = .grid
    @AppStorage(Self.showExternallyManagedAppsKey) var showExternallyManagedApps = true
    @FocusState private var searchFocused: Bool
    @State private var sidebarVisibility: NavigationSplitViewVisibility = .all
    @State private var showsResultsHeader = false
    @State private var searchSignalTask: Task<Void, Never>?
    @State private var isScrolledUnderToolbar = false
    @State private var isRefreshingUpdates = false
    @State var isRefreshingTaps = false
    @State var tapDialog: TapDialog?

    @State private var detailWidth: CGFloat = CHSize.contentWidth + 2 * CHSize.catalogInset

    var catalogWidth: CGFloat {
        CHSize.catalogWidth(availableWidth: detailWidth - 2 * CHSize.catalogInset)
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $sidebarVisibility) {
            SidebarView(
                selection: Binding(
                    get: { viewModel.selectedSidebar },
                    set: { viewModel.selectedSidebar = $0 }
                ),
                categoryService: categoryService,
                updatesCount: viewModel.updatesCount,
                installedCount: viewModel.installedCount(includingExternallyManaged: showExternallyManagedApps),
                adoptableCount: viewModel.adoptableCasks.count,
                savedCount: viewModel.savedCasks.count,
                tapsCount: localHomebrew.tapIndex.tapsWithCasks.count,
                categoryCounts: viewModel.categoryCounts
            )
            .navigationSplitViewColumnWidth(min: 245, ideal: 245, max: 300)
        } detail: {
            VStack(spacing: 0) {
                if showsResultsHeader {
                    SearchResultsHeader(viewModel: viewModel, maxWidth: catalogWidth)
                }

                detailContent
                    .environment(\.isAdoptPage, selectedSidebar == .library(.adopt))
                    .environment(\.showsTapBadges, !isTapsPage)
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { detailWidth = $0 }
            .onPreferenceChange(ScrolledUnderToolbarKey.self) { scrolled in
                isScrolledUnderToolbar = scrolled
            }
            // Hiding the backing outright also drops the scroll edge effect, so toggle it.
            .toolbarBackgroundVisibility(isScrolledUnderToolbar ? .visible : .hidden, for: .windowToolbar)
            .toolbar {
                TopBarTitle(title: sectionName, summary: topBarSummary)
                if !isUtilityPage {
                    catalogToolbar
                }
            }
            // On an empty background: search state changes per keystroke stay out of the catalog's environment.
            .background {
                Color.clear.modifier(CatalogSearch(
                    isEnabled: !isUtilityPage,
                    viewModel: viewModel,
                    isFocused: $searchFocused,
                    onSubmit: {
                        searchFocused = false
                        showsResultsHeader = !viewModel.searchText.isEmpty
                    }
                ))
            }
        }
        .modifier(TapPresentation(dialog: $tapDialog, viewModel: viewModel))
        .overlay {
            Button("") { searchFocused = true }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .allowsHitTesting(false)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ObservedStatusBarView(
                caskCount: viewModel.casks.count,
                brewVersion: localHomebrew.brewVersion,
                caskFlowRelease: categoryService.releaseTag
            )
        }
        .environment(\.catalogTextScale, catalogTextSize.scale)
        .containerBackground(for: .window) {
            WindowBackdrop()
        }
        .focusedSceneValue(\.catalogViewMode, $viewMode)
        .focusedSceneValue(\.sidebarVisibility, $sidebarVisibility)
        .windowToolbarFullScreenVisibility(.onHover)
        .tint(Color.chAccent)
        .task {
            async let icons: Void = imageCache.refreshIconManifest()
            await viewModel.load()
            await icons
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: NSApplication.didBecomeActiveNotification
            )
        ) { _ in
            Task {
                async let icons: Void = imageCache.refreshIconManifest()
                await viewModel.refreshIfStale()
                await icons
            }
        }
        .onChange(of: viewModel.selectedSidebar) { _, newValue in
            Analytics.pageOpened(newValue)
            if newValue == .discover(.topCharts) {
                Task { await viewModel.selectAnalyticsPeriod(viewModel.analyticsPeriod) }
            }
        }
        .onChange(of: viewMode) { _, newValue in
            Analytics.viewModeChanged(newValue)
        }
        .modifier(SearchTextObserver(
            viewModel: viewModel,
            showsResultsHeader: $showsResultsHeader,
            searchSignalTask: $searchSignalTask,
            searchFocused: $searchFocused
        ))
        .task {
            // The toolbar search field is the window's first key view.
            try? await Task.sleep(for: .milliseconds(300))
            searchFocused = false
        }
        .modifier(ResignFocusOnOutsideClick(
            isFocused: { searchFocused },
            resign: { searchFocused = false }
        ))
    }

    // MARK: - Top Bar

    private var catalogToolbar: CatalogToolbar {
        CatalogToolbar(
            sortOption: $viewModel.sortOption,
            sortOptions: sortOptions,
            viewMode: $viewMode,
            analyticsPeriod: selectedSidebar == .discover(.topCharts) ? viewModel.analyticsPeriod : nil,
            onSelectPeriod: { period in
                Analytics.topChartsPeriodChanged(period)
                Task { await viewModel.selectAnalyticsPeriod(period) }
            },
            recentWindow: selectedSidebar == .discover(.recentlyAdded) ? viewModel.recentlyAddedWindow : nil,
            onSelectWindow: {
                Analytics.recentWindowChanged($0)
                viewModel.selectRecentlyAddedWindow($0)
            },
            onUpdateAll: selectedSidebar == .library(.updates) && viewModel.updatesCount > 0
                ? {
                    let tokens = viewModel.updatableCasks.map(\.reference)
                    Analytics.updateAllTapped(count: tokens.count)
                    localHomebrew.send(.updateAll(tokens: tokens))
                }
                : nil,
            updateAllCount: viewModel.updatesCount,
            isUpdatingAll: localHomebrew.isUpdatingAll,
            isUpdatingHomebrew: localHomebrew.isUpdatingHomebrew,
            onRefreshUpdates: selectedSidebar == .library(.updates) ? { refreshUpdates() } : nil,
            isRefreshingUpdates: isRefreshingUpdates,
            greedyUpdates: selectedSidebar == .library(.updates) ? localHomebrew.greedyUpdates : nil,
            onToggleGreedy: { enabled in
                Analytics.greedyUpdatesChanged(enabled)
                localHomebrew.setGreedyUpdates(enabled)
            },
            showsSort: selectedSidebar != .discover(.featured) && !showsBrowseSections
                && selectedSidebar != .library(.taps),
            onRefreshTaps: isTapsPage ? { refreshTaps() } : nil,
            isRefreshingTaps: isRefreshingTaps,
            onAddTap: isTapsPage ? { tapDialog = .add } : nil
        )
    }

    private var topBarSummary: String? {
        let externalCount = showsExternallyManagedSection ? viewModel.filteredExternallyManagedCasks.count : 0
        if selectedSidebar == .library(.taps) { return tapsSummary }
        // Unsearched Browse lists every browsable cask; counting it needs no filter or sort pass.
        let count = showsBrowseSections ? viewModel.casks.count : viewModel.filteredCasks.count
        return isUtilityPage ? utilitySummary : String(localized: "\(count + externalCount) casks")
    }

    private var utilitySummary: String? {
        switch selectedSidebar {
        case .shelfSetup:
            return String(localized: .shelfSetupIgnoredCount(viewModel.adoptIgnoredCasks.count))
        case .maintenance:
            return maintenance.topBarSummary
        default:
            return nil
        }
    }

    private var isUtilityPage: Bool {
        selectedSidebar == .shelfSetup || selectedSidebar == .maintenance
    }

    // MARK: - Detail Content

    @ViewBuilder
    private var detailContent: some View {
        switch selectedSidebar {
        case .shelfSetup:
            ShelfSetupView(viewModel: viewModel)
        case .maintenance:
            MaintenanceView(model: maintenance)
        default:
            if viewModel.isLoading {
                ProgressView("Loading casks…")
                    .font(CHType.body)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = viewModel.errorMessage {
                errorView(error)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                catalogView
            }
        }
    }

    private var sectionName: String {
        switch selectedSidebar {
        case let .discover(item): return item.rawValue
        case let .library(item): return item.rawValue
        case .shelfSetup: return String(localized: .sidebarShelfSetup)
        case .maintenance: return String(localized: .sidebarHealth)
        case let .category(categoryID): return categoryService.displayName(for: categoryID)
        case let .tap(name): return name
        }
    }

    var selectedSidebar: SidebarSelection {
        viewModel.selectedSidebar
    }

    var heroCask: Cask? {
        guard showsBrowseSections else { return nil }
        return viewModel.heroCask
    }

    // Raw searchText would swap layout before results apply and flash a stale grid.
    var showsBrowseSections: Bool {
        selectedSidebar == .discover(.browse)
            && viewModel.appliedSearchText.isEmpty
    }

    func categoryInfo(for cask: Cask) -> CaskCategoryPresentation? {
        viewModel.categoryPresentation(for: cask)
    }
}

private extension ContentView {
    var sortOptions: [SortOption] {
        switch selectedSidebar {
        case .library(.installed):
            return SortOption.installed
        case .library(.saved):
            return SortOption.saved
        case .discover(.recentlyAdded):
            return SortOption.standard + [.oldest, .newest]
        default:
            return SortOption.standard
        }
    }

    func refreshUpdates() {
        isRefreshingUpdates = true
        Task {
            await viewModel.load()
            isRefreshingUpdates = false
        }
    }
}

// MARK: - Search

// searchText is read only below, so a keystroke never re-renders ContentView and its cards.
struct SearchResultsHeader: View {
    let viewModel: CaskCatalogViewModel
    let maxWidth: CGFloat

    var body: some View {
        Text("Results for “\(viewModel.searchText)”")
            .font(CHType.section)
            .foregroundStyle(Color.chTextTitle)
            .frame(maxWidth: maxWidth, alignment: .leading)
            .padding(.horizontal, CHSize.catalogInset)
            .frame(maxWidth: .infinity)
            .padding(.vertical, CHSpace.s4)
    }
}

private struct SearchTextObserver: ViewModifier {
    let viewModel: CaskCatalogViewModel
    @Binding var showsResultsHeader: Bool
    @Binding var searchSignalTask: Task<Void, Never>?
    var searchFocused: FocusState<Bool>.Binding

    func body(content: Content) -> some View {
        content.onChange(of: viewModel.searchText) { _, newValue in
            searchSignalTask?.cancel()
            if !newValue.isEmpty {
                searchSignalTask = Task {
                    try? await Task.sleep(for: .seconds(2))
                    guard !Task.isCancelled else { return }
                    Analytics.searchPerformed(results: viewModel.filteredCasks.count)
                }
            }
            if newValue.isEmpty {
                if showsResultsHeader { searchFocused.wrappedValue = false }
                showsResultsHeader = false
            }
        }
    }
}

// Bindable, not a Binding: a Binding's value change would re-run this body on every keystroke.
private struct CatalogSearch: ViewModifier {
    let isEnabled: Bool
    @Bindable var viewModel: CaskCatalogViewModel
    var isFocused: FocusState<Bool>.Binding
    let onSubmit: () -> Void

    func body(content: Content) -> some View {
        if isEnabled {
            content
                .searchable(text: $viewModel.searchText, placement: .toolbar, prompt: Text("Search apps…"))
                .searchFocused(isFocused)
                .onSubmit(of: .search, onSubmit)
        } else {
            content
        }
    }
}

// MARK: - Outside-Click Focus Handling

struct ResignFocusOnOutsideClick: ViewModifier {
    let isFocused: () -> Bool
    let resign: () -> Void
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onAppear {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
                    if isFocused(),
                       let frameView = event.window?.contentView?.superview,
                       !Self.isSearchInput(frameView.hitTest(event.locationInWindow)) {
                        DispatchQueue.main.async {
                            guard isFocused() else { return }
                            resign()
                        }
                    }
                    return event
                }
            }
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
    }

    // Resigning mid-click on the clear button commits the old text before the field empties.
    private static func isSearchInput(_ view: NSView?) -> Bool {
        sequence(first: view, next: { $0?.superview })
            .contains { $0 is NSTextView || $0 is NSSearchField }
    }
}

#Preview {
    let categories = CategoryService()
    let recent = RecentlyAddedService()
    let homebrew = LocalHomebrewService()
    let catalog = CaskCatalogViewModel(
        apiClient: BrewAPIClient(),
        categoryService: categories,
        recentlyAdded: recent,
        localHomebrew: homebrew
    )
    ContentView(viewModel: catalog)
        .environment(categories)
        .environment(recent)
        .environment(homebrew)
        .environment(ImageCacheService())
        .environment(MaintenanceViewModel(
            localHomebrew: homebrew,
            catalog: catalog,
            clearImageCache: {}
        ))
}
