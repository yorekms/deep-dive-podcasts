import AppIntents
import Foundation

// MARK: - iOS 17 Interactive Home Screen Widget AudioPlaybackIntents
// Conforming to AudioPlaybackIntent wakes Resonance's main process in the background
// so Play/Pause, Next Unplayed, Mark Listened, Surprise Me, and Up-Next work in 1 tap
// right from the Home Screen without forcing the app open!

struct TogglePlaybackWidgetIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Play or Pause Resonance"
    static var description = IntentDescription("Toggles podcast playback in Resonance.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await ResonanceWidgetCommandRunner.run(.togglePlayPause)
        #endif
        return .result()
    }
}

struct NextUnplayedWidgetIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Next Unplayed Episode"
    static var description = IntentDescription("Advances Resonance to the next unplayed episode.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await ResonanceWidgetCommandRunner.run(.nextUnplayed)
        #endif
        return .result()
    }
}

struct MarkListenedAndSkipWidgetIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Mark Listened and Skip"
    static var description = IntentDescription("Marks the current episode as listened and starts the next unplayed episode.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await ResonanceWidgetCommandRunner.run(.markListenedAndSkip)
        #endif
        return .result()
    }
}

struct SurpriseMeWidgetIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Surprise Me Random Unplayed"
    static var description = IntentDescription("Starts a random unplayed Deep Dive episode in Resonance.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await ResonanceWidgetCommandRunner.run(.surpriseMe)
        #endif
        return .result()
    }
}

struct PlaySpecificEpisodeWidgetIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Play Episode"
    static var description = IntentDescription("Plays a specific episode from your Resonance Up-Next queue.")

    @Parameter(title: "Episode ID")
    var driveId: String

    init() {
        self.driveId = ""
    }

    init(driveId: String) {
        self.driveId = driveId
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        if !driveId.isEmpty {
            await ResonanceWidgetCommandRunner.run(.playEpisode(driveId))
        }
        #endif
        return .result()
    }
}
