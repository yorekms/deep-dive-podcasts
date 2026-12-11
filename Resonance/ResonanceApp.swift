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
        case player, browse, random, downloads
    }

    @ObservedObject var catalog: CatalogService
    @ObservedObject var player: AudioPlayerEngine
    @ObservedObject var offline: OfflineStore

    @State private var selectedTab: MainTab = .player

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
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top App Header
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(
                            LinearGradient(
                                colors: [ResonancePalette.cyan, Color.blue],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Text("RS")
                        .font(.caption.weight(.black))
                        .foregroundStyle(.black)
                }
                .frame(width: 30, height: 30)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Resonance")
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(.white)
                    Text(catalog.isSyncing
                         ? "Syncing 15 Subject Hubs..."
                         : "\(catalog.episodes.count) eps · \(max(15, catalog.channels.count)) hubs · Native iOS")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    Task { await catalog.refreshCatalog() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(ResonancePalette.cyan)
                        .frame(width: 32, height: 32)
                        .background(ResonancePalette.card)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(ResonancePalette.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(ResonancePalette.background)

            Divider().overlay(ResonancePalette.border)

            TabView(selection: $selectedTab) {
                NowPlayingView(
                    catalog: catalog,
                    player: player,
                    offline: offline,
                    onJumpToBrowse: { selectedTab = .browse },
                    onPlayRandom: { playRandomEpisode() }
                )
                .tabItem {
                    Label("Player", systemImage: "play.circle.fill")
                }
                .tag(MainTab.player)

                ZStack(alignment: .bottom) {
                    CatalogAndTrialsView(
                        lockedToClinicalTrials: false,
                        catalog: catalog,
                        player: player,
                        offline: offline,
                        onSelectEpisodeToPlay: { ep, list in
                            player.loadEpisode(ep, playlist: list, autoPlay: true)
                            selectedTab = .player
                        }
                    )
                    MiniPlayerBar(player: player, clock: player.clock) {
                        selectedTab = .player
                    }
                }
                .tabItem {
                    Label("Episodes", systemImage: "square.grid.2x2.fill")
                }
                .tag(MainTab.browse)

                VStack(spacing: 16) {
                    Image(systemName: "shuffle.circle.fill")
                        .font(.system(size: 52))
                        .foregroundStyle(ResonancePalette.cyan)
                    Text("Rolling a Random Episode...")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                    Button {
                        playRandomEpisode()
                        selectedTab = .player
                    } label: {
                        Label("Play Random Episode", systemImage: "shuffle")
                            .font(.subheadline.weight(.heavy))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 12)
                            .background(ResonancePalette.cyan)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(ResonancePalette.background.ignoresSafeArea())
                .tabItem {
                    Label("Random", systemImage: "shuffle")
                }
                .tag(MainTab.random)

                ZStack(alignment: .bottom) {
                    OfflineDownloadsView(
                        catalog: catalog,
                        player: player,
                        offline: offline,
                        onSelectEpisodeToPlay: { ep, list in
                            player.loadEpisode(ep, playlist: list, autoPlay: true)
                            selectedTab = .player
                        }
                    )
                    MiniPlayerBar(player: player, clock: player.clock) {
                        selectedTab = .player
                    }
                }
                .tabItem {
                    Label("Downloads", systemImage: "arrow.down.circle.fill")
                }
                .tag(MainTab.downloads)
            }
            .tint(ResonancePalette.cyan)
            .onChange(of: selectedTab) { _, newTab in
                guard newTab == .random else { return }
                playRandomEpisode()
                Task { @MainActor in
                    selectedTab = .player
                }
            }
        }
        .task {
            if catalog.episodes.isEmpty {
                await catalog.refreshCatalog()
            } else if !catalog.isCacheFresh {
                // Only auto-sync 23 MB of hub JSONs in the background when cache is >6 hours old (manual ↻ always refreshes immediately)
                Task { await catalog.refreshCatalog() }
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
