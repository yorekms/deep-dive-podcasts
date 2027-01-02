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
    @State private var molecularViewerTarget: MolecularViewerTarget?

    private func molecularTarget(fromCinemaURL url: URL) -> MolecularViewerTarget? {
        let host = url.host?.lowercased() ?? ""
        let path = url.path.lowercased()
        guard host == "yorekms.github.io", path.contains("/deep-dive-podcasts/hub/cinema") else {
            return nil
        }
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let q = Dictionary(
            (comps?.queryItems ?? []).compactMap { item -> (String, String)? in
                guard let v = item.value, !v.isEmpty else { return nil }
                return (item.name.lowercased(), v)
            },
            uniquingKeysWith: { first, _ in first }
        )
        let ep = player.activeEpisode
        if path.contains("/pocket-lab") {
            let pdb = (q["pdb"] ?? ep?.pdbs.first?.id ?? "8EF5").uppercased()
            let phVal = q["ph"].flatMap(Double.init)
            let viscVal = q["visc"].flatMap(Double.init)
            return MolecularViewerTarget(
                kind: .pocketLab(pdbId: pdb, title: ep?.splitTitle.headline ?? "PDB \(pdb)", pH: phVal, viscosityCp: viscVal),
                driveId: ep?.driveId,
                epNumber: ep?.epNumber
            )
        }
        if path.contains("/action-cinema") {
            if let fid = q["film"], let film = catalog.actionFilm(forId: fid) {
                return MolecularViewerTarget(kind: .actionFilm(film), driveId: ep?.driveId, epNumber: ep?.epNumber)
            }
            return MolecularViewerTarget(kind: .videoCatalog(tab: .action), driveId: ep?.driveId, epNumber: ep?.epNumber)
        }
        if path.contains("/powers-of-ten") {
            if let pid = q["ep"], let pot = catalog.powersOfTenEpisode(forId: pid) {
                return MolecularViewerTarget(kind: .powersOfTen(pot), driveId: ep?.driveId, epNumber: ep?.epNumber)
            }
            return MolecularViewerTarget(kind: .videoCatalog(tab: .powers), driveId: ep?.driveId, epNumber: ep?.epNumber)
        }
        if path.contains("/studio") {
            if let m = q["m"], let film = catalog.actionFilm(forId: m) {
                return MolecularViewerTarget(kind: .actionFilm(film), driveId: ep?.driveId, epNumber: ep?.epNumber)
            }
            return MolecularViewerTarget(kind: .studio(tab: q["tab"], m: q["m"]), driveId: ep?.driveId, epNumber: ep?.epNumber)
        }
        if path.contains("/mechanism-lab"), let mId = q["m"], let rig = catalog.mechanismRig(forId: mId) {
            return MolecularViewerTarget(kind: .mechanism(rig), driveId: ep?.driveId, epNumber: ep?.epNumber)
        }
        if let slug = q["slug"] ?? q["scene"] {
            let hero = catalog.cinemaHeroes.first { $0.slug == slug }
            return MolecularViewerTarget(
                kind: .hero(slug: slug, label: hero?.shortLabel ?? slug, isShowcase: hero?.isShowcase ?? slug.hasPrefix("showcase_")),
                driveId: ep?.driveId ?? hero?.driveId,
                epNumber: ep?.epNumber ?? hero?.ep
            )
        }
        if let pdb = q["pdb"]?.uppercased(), pdb.count == 4 {
            let allPdbs = ep?.pdbs.map(\.id) ?? [pdb]
            return MolecularViewerTarget(
                kind: .pdb(id: pdb, allPdbs: allPdbs.isEmpty ? [pdb] : allPdbs, title: ep?.splitTitle.headline ?? "PDB \(pdb)"),
                driveId: ep?.driveId,
                epNumber: ep?.epNumber
            )
        }
        if q["mode"]?.lowercased() == "atlas" {
            return MolecularViewerTarget(kind: .atlasLibrary, driveId: ep?.driveId, epNumber: ep?.epNumber)
        }
        return MolecularViewerTarget(kind: .cinemaLibrary, driveId: ep?.driveId, epNumber: ep?.epNumber)
    }

    private func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "resonance" else { return }
        let host = (url.host ?? "").lowercased()
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let q = Dictionary(
            (comps?.queryItems ?? []).compactMap { item -> (String, String)? in
                guard let v = item.value, !v.isEmpty else { return nil }
                return (item.name.lowercased(), v)
            },
            uniquingKeysWith: { first, _ in first }
        )

        switch host {
        case "play":
            selectedTab = .player
            if let did = q["driveid"],
               let ep = catalog.episodes.first(where: { $0.driveId == did }) {
                if player.activeEpisode?.driveId == ep.driveId {
                    if !player.isPlaying { player.play() }
                } else {
                    player.loadEpisode(ep, autoPlay: true)
                }
            } else if !player.isPlaying {
                player.play()
            }
        case "shuffle":
            playRandomEpisode()
        default:
            selectedTab = .player
        }
    }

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
        .environment(\.openMolecularViewer, OpenMolecularViewerAction { target in
            molecularViewerTarget = target
        })
        .environment(\.openURL, OpenURLAction { url in
            if let cinemaTarget = molecularTarget(fromCinemaURL: url) {
                molecularViewerTarget = cinemaTarget
                return .handled
            }
            if let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                inAppSafariURL = IdentifiableURL(url: url)
                return .handled
            }
            return .systemAction
        })
        .sheet(isPresented: $showSettingsSheet) {
            SettingsSheetView(catalog: catalog, player: player, offline: offline)
        }
        .fullScreenCover(item: $molecularViewerTarget) { target in
            MolecularViewerSheet(
                initialTarget: target,
                catalog: catalog,
                player: player,
                onOpenInSafari: { externalURL in
                    molecularViewerTarget = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        inAppSafariURL = IdentifiableURL(url: externalURL)
                    }
                },
                onDismiss: {
                    molecularViewerTarget = nil
                }
            )
        }
        .sheet(item: $inAppSafariURL) { item in
            InAppSafariView(url: item.url)
                .ignoresSafeArea()
        }
        .onOpenURL { url in
            handleDeepLink(url)
        }
        .task {
            if catalog.episodes.isEmpty {
                await catalog.refreshCatalog()
            } else if !catalog.isCacheFresh {
                // Only auto-sync hub JSONs in the background when cache is >6 hours old (manual ↻ always refreshes immediately)
                Task { await catalog.refreshCatalog() }
            } else {
                Task { await catalog.ensureWorkedCalculationsLoaded() }
                Task { await catalog.ensureMolecularGraphLoaded() }
                Task { await catalog.ensureCinemaCatalogLoaded() }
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
            player.syncWidgetSnapshot(force: true)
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
