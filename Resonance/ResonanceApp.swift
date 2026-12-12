import SwiftUI

@main
struct ResonanceApp: App {
    @StateObject private var catalog = CatalogService.shared
    @StateObject private var player = AudioPlayerEngine.shared
    @StateObject private var offline = OfflineStore.shared

    var body: some Scene {
        WindowGroup {
            RootContentView(catalog: catalog, player: player, offline: offline)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootContentView: View {
    enum MainTab: Hashable {
        case player, browse, library, downloads
    }

    @ObservedObject var catalog: CatalogService
    @ObservedObject var player: AudioPlayerEngine
    @ObservedObject var offline: OfflineStore

    @State private var selectedTab: MainTab = .player
    @State private var showSettingsSheet: Bool = false
    @State private var inAppSafariURL: IdentifiableURL?

    private func playRandomEpisode() {
        let all = catalog.episodes
        guard !all.isEmpty else { return }
        let currentId = player.activeEpisode?.driveId
        let unplayed = all.filter { !player.isListened($0.driveId) && $0.driveId != currentId }
        let pool = !unplayed.isEmpty ? unplayed : all.filter { $0.driveId != currentId }
        let candidates = !pool.isEmpty ? pool : all
        guard let pick = candidates.randomElement() else { return }
        var shuffledQueue = candidates.filter { $0.driveId != pick.driveId }.shuffled()
        shuffledQueue.insert(pick, at: 0)
        player.loadEpisode(pick, playlist: shuffledQueue, autoPlay: true)
        selectedTab = .player
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                NowPlayingView(
                    catalog: catalog,
                    player: player,
                    offline: offline,
                    onJumpToBrowse: { selectedTab = .browse },
                    onPlayRandom: { playRandomEpisode() },
                    onOpenSettings: { showSettingsSheet = true }
                )
            }
            .tabItem {
                Label("Player", systemImage: "play.circle.fill")
            }
            .tag(MainTab.player)

            NavigationStack {
                ZStack(alignment: .bottom) {
                    CatalogAndTrialsView(
                        lockedToClinicalTrials: false,
                        catalog: catalog,
                        player: player,
                        offline: offline,
                        onSelectEpisodeToPlay: { ep, list in
                            player.loadEpisode(ep, playlist: list, autoPlay: true)
                            selectedTab = .player
                        },
                        onPlayRandom: { playRandomEpisode() },
                        onOpenSettings: { showSettingsSheet = true }
                    )
                    MiniPlayerBar(player: player, clock: player.clock) {
                        selectedTab = .player
                    }
                }
            }
            .tabItem {
                Label("Browse", systemImage: "square.grid.2x2.fill")
            }
            .tag(MainTab.browse)

            NavigationStack {
                ZStack(alignment: .bottom) {
                    LibraryView(
                        catalog: catalog,
                        player: player,
                        offline: offline,
                        onSelectEpisodeToPlay: { ep, list in
                            player.loadEpisode(ep, playlist: list, autoPlay: true)
                            selectedTab = .player
                        },
                        onJumpToMoment: { moment in
                            player.jumpToMoment(moment, catalog: catalog)
                            selectedTab = .player
                        },
                        onOpenSettings: { showSettingsSheet = true }
                    )
                    MiniPlayerBar(player: player, clock: player.clock) {
                        selectedTab = .player
                    }
                }
            }
            .tabItem {
                Label("Library", systemImage: "books.vertical.fill")
            }
            .tag(MainTab.library)

            NavigationStack {
                ZStack(alignment: .bottom) {
                    OfflineDownloadsView(
                        catalog: catalog,
                        player: player,
                        offline: offline,
                        onSelectEpisodeToPlay: { ep, list in
                            player.loadEpisode(ep, playlist: list, autoPlay: true)
                            selectedTab = .player
                        },
                        onOpenSettings: { showSettingsSheet = true }
                    )
                    MiniPlayerBar(player: player, clock: player.clock) {
                        selectedTab = .player
                    }
                }
            }
            .tabItem {
                Label("Downloads", systemImage: "arrow.down.circle.fill")
            }
            .tag(MainTab.downloads)
        }
        .tint(ResonancePalette.cyan)
        .environment(\.openURL, OpenURLAction { url in
            if let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                inAppSafariURL = IdentifiableURL(url: url)
                return .handled
            }
            return .systemAction
        })
        .sheet(isPresented: $showSettingsSheet) {
            SettingsSheetView(catalog: catalog, player: player, offline: offline)
        }
        .sheet(item: $inAppSafariURL) { item in
            InAppSafariView(url: item.url)
                .ignoresSafeArea()
        }
        .task {
            if catalog.episodes.isEmpty {
                await catalog.refreshCatalog()
            } else if !catalog.isCacheFresh {
                // Only auto-sync hub JSONs in the background when cache is >6 hours old (manual ↻ always refreshes immediately)
                Task { await catalog.refreshCatalog() }
            } else {
                Task { await catalog.ensureWorkedCalculationsLoaded() }
            }
            if !catalog.episodes.isEmpty {
                player.hydrateManualQueue(from: catalog.episodes)
            }
            if player.activeEpisode == nil, !catalog.episodes.isEmpty {
                let restored = player.lastActiveDriveId.flatMap { id in
                    catalog.episodes.first { $0.driveId == id }
                }
                if let initialEp = restored ?? catalog.episodes.first {
                    player.loadEpisode(initialEp, playlist: catalog.episodes, autoPlay: false)
                }
            }
        }
        .onChange(of: catalog.episodes.count) { _, _ in
            if !catalog.episodes.isEmpty {
                player.hydrateManualQueue(from: catalog.episodes)
            }
            if player.activeEpisode == nil, !catalog.episodes.isEmpty {
                let restored = player.lastActiveDriveId.flatMap { id in
                    catalog.episodes.first { $0.driveId == id }
                }
                if let initialEp = restored ?? catalog.episodes.first {
                    player.loadEpisode(initialEp, playlist: catalog.episodes, autoPlay: false)
                }
            } else {
                player.refreshUpNextIfNeeded()
            }
        }
    }
}
