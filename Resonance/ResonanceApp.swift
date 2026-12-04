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
        case player, browse, trials, downloads
    }

    @ObservedObject var catalog: CatalogService
    @ObservedObject var player: AudioPlayerEngine
    @ObservedObject var offline: OfflineStore

    @State private var selectedTab: MainTab = .player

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
                    Text("DD")
                        .font(.caption.weight(.black))
                        .foregroundStyle(.black)
                }
                .frame(width: 30, height: 30)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Deep Dive Player")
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
                    onJumpToTrials: { selectedTab = .trials }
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
                    MiniPlayerBar(player: player) {
                        selectedTab = .player
                    }
                }
                .tabItem {
                    Label("Episodes", systemImage: "square.grid.2x2.fill")
                }
                .tag(MainTab.browse)

                ZStack(alignment: .bottom) {
                    CatalogAndTrialsView(
                        lockedToClinicalTrials: true,
                        catalog: catalog,
                        player: player,
                        offline: offline,
                        onSelectEpisodeToPlay: { ep, list in
                            player.loadEpisode(ep, playlist: list, autoPlay: true)
                            selectedTab = .player
                        }
                    )
                    MiniPlayerBar(player: player) {
                        selectedTab = .player
                    }
                }
                .tabItem {
                    Label("Trials", systemImage: "cross.vial.fill")
                }
                .tag(MainTab.trials)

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
                    MiniPlayerBar(player: player) {
                        selectedTab = .player
                    }
                }
                .tabItem {
                    Label("Downloads", systemImage: "arrow.down.circle.fill")
                }
                .tag(MainTab.downloads)
            }
            .tint(ResonancePalette.cyan)
        }
        .task {
            if catalog.episodes.isEmpty {
                await catalog.refreshCatalog()
            } else {
                Task { await catalog.refreshCatalog() }
            }
            if player.activeEpisode == nil, let first = catalog.episodes.first {
                player.loadEpisode(first, playlist: catalog.episodes, autoPlay: false)
            }
        }
        .onChange(of: catalog.episodes.count) { _, _ in
            if player.activeEpisode == nil, let first = catalog.episodes.first {
                player.loadEpisode(first, playlist: catalog.episodes, autoPlay: false)
            }
        }
    }
}
