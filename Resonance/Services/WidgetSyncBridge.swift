import Foundation

// MARK: - Main-App Execution Bridge for iOS 17 Interactive Widget AudioPlaybackIntents

enum ResonanceWidgetCommand: Sendable {
    case togglePlayPause
    case nextUnplayed
    case markListenedAndSkip
    case surpriseMe
    case playEpisode(String)
}

@MainActor
enum ResonanceWidgetCommandRunner {
    static func run(_ command: ResonanceWidgetCommand) async {
        let catalog = CatalogService.shared
        let player = AudioPlayerEngine.shared

        if catalog.episodes.isEmpty {
            await catalog.refreshCatalog()
        }
        guard !catalog.episodes.isEmpty else {
            player.syncWidgetSnapshot(force: true)
            return
        }

        player.hydrateManualQueue(from: catalog.episodes)

        if player.activeEpisode == nil {
            let restored = player.lastActiveDriveId.flatMap { id in
                catalog.episodes.first { $0.driveId == id }
            }
            if let initial = restored ?? catalog.episodes.first {
                player.loadEpisode(initial, playlist: catalog.episodes, autoPlay: false)
            }
        }

        switch command {
        case .togglePlayPause:
            player.togglePlayPause()

        case .nextUnplayed:
            player.playNextEpisode()

        case .markListenedAndSkip:
            if let cur = player.activeEpisode {
                player.markListenedAndSkip(cur.driveId)
            } else {
                player.playNextEpisode()
            }

        case .surpriseMe:
            let all = catalog.episodes
            let currentId = player.activeEpisode?.driveId
            let unplayed = all.filter { !player.isListened($0.driveId) && $0.driveId != currentId }
            let pool = !unplayed.isEmpty ? unplayed : all.filter { $0.driveId != currentId }
            let candidates = !pool.isEmpty ? pool : all
            if let pick = candidates.randomElement() {
                var shuffled = candidates.filter { $0.driveId != pick.driveId }.shuffled()
                shuffled.insert(pick, at: 0)
                player.loadEpisode(pick, playlist: shuffled, autoPlay: true)
            }

        case .playEpisode(let driveId):
            if let ep = catalog.episodes.first(where: { $0.driveId == driveId }) {
                if player.activeEpisode?.driveId == ep.driveId {
                    if !player.isPlaying { player.play() }
                } else {
                    player.loadEpisode(ep, autoPlay: true)
                }
            }
        }

        player.syncWidgetSnapshot(force: true)
    }
}
