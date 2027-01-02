import SwiftUI

struct NowPlayingView: View {
    @ObservedObject var catalog: CatalogService
    @ObservedObject var player: AudioPlayerEngine
    @ObservedObject var offline: OfflineStore
    let onJumpToBrowse: () -> Void
    let onPlayRandom: () -> Void
    let onOpenSettings: () -> Void

    enum StudyDrawer: String, Identifiable {
        case none, graph, research, transcript, study
        var id: String { rawValue }
    }

    enum ResearchSubTab: String, Identifiable {
        case dossier, sources, math
        var id: String { rawValue }
    }

    enum StudySubTab: String, Identifiable {
        case recap, quiz, moments
        var id: String { rawValue }
    }

    @State private var isOverviewExpanded: Bool = false
    @State private var openDrawer: StudyDrawer = .none
    @State private var researchSubTab: ResearchSubTab = .sources
    @State private var studySubTab: StudySubTab = .recap
    @State private var transcriptDoc: TranscriptDocument?
    @State private var isLoadingTranscript: Bool = false
    @State private var followTranscript: Bool = true
    @State private var transcriptQuery: String = ""
    @State private var quizSelections: [Int: Int] = [:]
    @State private var showSpeedSheet: Bool = false
    @State private var showSleepSheet: Bool = false
    @State private var showQueueSheet: Bool = false
    @State private var recentlySavedMoment: AudioMoment?
    @State private var editingMoment: AudioMoment?
    @State private var markedListenedBannerDriveId: String?
    @Environment(\.openURL) private var openURL
    @Environment(\.openMolecularViewer) private var openMolecularViewer

    var body: some View {
        ScrollView {
            if let ep = player.activeEpisode {
                let accent = Color(hex: ep.accentHex)
                let split = ep.splitTitle
                let extraNotes = ep.description.trimmingCharacters(in: .whitespacesAndNewlines)
                let hasExpandable = !split.overflow.isEmpty || split.headline.count > 95 || extraNotes.count > 80
                let companionDebate = ep.pairedWith.flatMap { pid in
                    catalog.episodes.first { $0.driveId == pid }
                }

                VStack(alignment: .leading, spacing: 14) {
                    // Main Hero Player Card (Transport buttons locked in place; overview expands below controls)
                    ZStack(alignment: .top) {
                        // Subtle ambient Hub-accent glow
                        RadialGradient(
                            colors: [accent.opacity(0.22), Color.clear],
                            center: .topLeading,
                            startRadius: 10,
                            endRadius: 240
                        )
                        .allowsHitTesting(false)

                        VStack(alignment: .leading, spacing: 14) {
                            // Hero Artwork + Title Block
                            HStack(alignment: .top, spacing: 14) {
                                EpisodeCoverArtwork(
                                    hubSlug: ep.primaryHub,
                                    urlString: ep.coverUrl,
                                    accent: accent,
                                    size: 92,
                                    cornerRadius: 16
                                )
                                .shadow(color: accent.opacity(0.25), radius: 12, y: 4)

                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(alignment: .center, spacing: 6) {
                                        Text(ep.channelTitle.uppercased())
                                            .font(.caption2.weight(.heavy))
                                            .foregroundStyle(accent)
                                            .lineLimit(1)

                                        Spacer(minLength: 4)

                                        downloadTopButton(for: ep)
                                    }

                                    if let tierLbl = ep.trial?.tierLabel {
                                        Text("🧪 \(tierLbl)")
                                            .font(.caption2.weight(.bold))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(ResonancePalette.emerald.opacity(0.16))
                                            .foregroundStyle(ResonancePalette.emerald)
                                            .clipShape(Capsule())
                                    } else if let series = ep.primarySeries {
                                        let sColor = Color(hex: series.tintHex)
                                        Text(series.badgeText)
                                            .font(.caption2.weight(.bold))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(sColor.opacity(0.16))
                                            .foregroundStyle(sColor)
                                            .clipShape(Capsule())
                                    }

                                    Text(split.headline)
                                        .font(.headline.weight(.bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(2)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .onTapGesture {
                                            if hasExpandable {
                                                withAnimation(.easeInOut(duration: 0.2)) {
                                                    isOverviewExpanded.toggle()
                                                }
                                            }
                                        }

                                    let _ = player.progressRevision
                                    let listenCnt = player.playCount(for: ep.driveId)
                                    let isListened = listenCnt > 0
                                    HStack(spacing: 6) {
                                        Button {
                                            if isListened {
                                                Haptics.light()
                                                player.setPlayCount(0, for: ep.driveId)
                                                if markedListenedBannerDriveId == ep.driveId {
                                                    markedListenedBannerDriveId = nil
                                                }
                                            } else {
                                                Haptics.success()
                                                player.setPlayCount(1, for: ep.driveId)
                                                markedListenedBannerDriveId = ep.driveId
                                                let targetId = ep.driveId
                                                Task {
                                                    try? await Task.sleep(nanoseconds: 6_000_000_000)
                                                    await MainActor.run {
                                                        if markedListenedBannerDriveId == targetId {
                                                            markedListenedBannerDriveId = nil
                                                        }
                                                    }
                                                }
                                            }
                                        } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: isListened ? "checkmark.circle.fill" : "circle")
                                                    .font(.system(size: 11, weight: .bold))
                                                Text(listenCnt > 1 ? "Listened \(listenCnt)×" : (isListened ? "Listened" : "Mark Listened"))
                                                    .font(.caption2.weight(.heavy))
                                                    .lineLimit(1)
                                            }
                                            .fixedSize(horizontal: true, vertical: false)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(isListened ? ResonancePalette.emerald.opacity(0.22) : Color.white.opacity(0.08))
                                            .foregroundStyle(isListened ? ResonancePalette.emerald : .white.opacity(0.85))
                                            .clipShape(Capsule())
                                            .overlay(
                                                Capsule().stroke(isListened ? ResonancePalette.emerald.opacity(0.55) : Color.white.opacity(0.16), lineWidth: 1)
                                            )
                                        }
                                        .buttonStyle(.plain)

                                        if offline.isSavedOffline(ep.driveId) && !hasExpandable {
                                            Label("Offline", systemImage: "arrow.down.circle.fill")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(ResonancePalette.emerald)
                                                .lineLimit(1)
                                        }
                                        if hasExpandable {
                                            Spacer(minLength: 0)
                                            Button {
                                                withAnimation(.easeInOut(duration: 0.2)) {
                                                    isOverviewExpanded.toggle()
                                                }
                                            } label: {
                                                Label(
                                                    isOverviewExpanded ? "Hide Notes" : "Notes",
                                                    systemImage: isOverviewExpanded ? "chevron.up" : "chevron.down"
                                                )
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(ResonancePalette.cyan)
                                                .lineLimit(1)
                                                .fixedSize(horizontal: true, vertical: false)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }

                            // Quick "Marked Listened -> Skip to Next Unplayed" Banner
                            if markedListenedBannerDriveId == ep.driveId {
                                HStack(spacing: 8) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(ResonancePalette.emerald)
                                    Text("Marked as Listened")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white.opacity(0.92))
                                    Spacer()
                                    Button {
                                        Haptics.medium()
                                        markedListenedBannerDriveId = nil
                                        player.playNextEpisode()
                                    } label: {
                                        Label("Next Unplayed", systemImage: "forward.end.fill")
                                            .font(.caption2.weight(.heavy))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(ResonancePalette.emerald)
                                            .foregroundStyle(.black)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(ResonancePalette.emerald.opacity(0.14))
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            }

                            // Resumed Position Banner
                            if let resumed = player.resumedBannerTime {
                                HStack {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .font(.caption)
                                        .foregroundStyle(ResonancePalette.cyan)
                                    Text("Resumed at \(TimeFormatter.clock(resumed))")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.white.opacity(0.9))
                                    Spacer()
                                    Button("Start Over") {
                                        Haptics.light()
                                        player.restartFromBeginning()
                                    }
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(ResonancePalette.cyan)
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(ResonancePalette.cyan.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            }

                            // Isolated Scrubber Bar (only this row observes PlaybackClock 1×/sec!)
                            PlayerScrubberBar(
                                clock: player.clock,
                                isBuffering: player.isBuffering,
                                accent: accent,
                                onSeek: { player.seek(to: $0) }
                            )

                            // Primary Transport Row
                            HStack(spacing: 18) {
                                Button {
                                    Haptics.light()
                                    player.playPreviousEpisode()
                                } label: {
                                    Image(systemName: "backward.end.fill")
                                        .font(.system(size: 18, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.85))
                                        .frame(width: 42, height: 42)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    Haptics.light()
                                    player.skip(by: -Double(player.skipBackwardSeconds))
                                } label: {
                                    Image(systemName: SkipSymbol.backward(player.skipBackwardSeconds))
                                        .font(.system(size: 25, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 48, height: 48)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    Haptics.medium()
                                    player.togglePlayPause()
                                } label: {
                                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                        .font(.system(size: 27, weight: .black))
                                        .foregroundStyle(.black)
                                        .frame(width: 66, height: 66)
                                        .background(accent)
                                        .clipShape(Circle())
                                        .shadow(color: accent.opacity(0.45), radius: 14, y: 4)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    Haptics.light()
                                    player.skip(by: Double(player.skipForwardSeconds))
                                } label: {
                                    Image(systemName: SkipSymbol.forward(player.skipForwardSeconds))
                                        .font(.system(size: 25, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 48, height: 48)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    Haptics.light()
                                    player.playNextEpisode()
                                } label: {
                                    Image(systemName: "forward.end.fill")
                                        .font(.system(size: 18, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.85))
                                        .frame(width: 42, height: 42)
                                }
                                .buttonStyle(.plain)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 2)

                            Divider().overlay(Color.white.opacity(0.08))

                            // Calm Single Utility Strip (Speed · Sleep · AirPlay · Favorite · Share · More)
                            HStack(spacing: 0) {
                                // 1. Playback Speed Popover
                                Button {
                                    Haptics.selection()
                                    showSpeedSheet = true
                                } label: {
                                    VStack(spacing: 3) {
                                        Text(formatSpeed(player.playbackRate))
                                            .font(.caption.monospacedDigit().weight(.heavy))
                                            .foregroundStyle(abs(player.playbackRate - 1.0) > 0.01 ? ResonancePalette.cyan : .white)
                                        Text("Speed")
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 42)
                                }
                                .buttonStyle(.plain)

                                // 2. Sleep Timer Sheet
                                Button {
                                    Haptics.selection()
                                    showSleepSheet = true
                                } label: {
                                    let isSleepActive = player.sleepTimer != .off
                                    VStack(spacing: 3) {
                                        Image(systemName: isSleepActive ? "moon.zzz.fill" : "moon")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(isSleepActive ? ResonancePalette.amber : .white.opacity(0.88))
                                        Text(sleepShortLabel)
                                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                                            .foregroundStyle(isSleepActive ? ResonancePalette.amber : .secondary)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 42)
                                }
                                .buttonStyle(.plain)

                                // 3. Native AirPlay / Speaker Route Picker
                                VStack(spacing: 2) {
                                    AirPlayRoutePickerButton()
                                        .frame(width: 38, height: 24)
                                    Text("Output")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 42)

                                // 4. Favorite / Bookmark Episode
                                Button {
                                    Haptics.light()
                                    player.toggleFavorite(ep.driveId)
                                } label: {
                                    let fav = player.isFavorite(ep.driveId)
                                    VStack(spacing: 3) {
                                        Image(systemName: fav ? "heart.fill" : "heart")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(fav ? Color.pink : .white.opacity(0.88))
                                        Text(fav ? "Saved" : "Save")
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(fav ? Color.pink : .secondary)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 42)
                                }
                                .buttonStyle(.plain)

                                // 5. Native iOS Share Episode Link
                                ShareLink(
                                    item: ep.shareURL,
                                    subject: Text(split.headline),
                                    message: Text("Deep Dive Podcast: “\(split.headline)” (\(ep.channelTitle))")
                                ) {
                                    VStack(spacing: 3) {
                                        Image(systemName: "square.and.arrow.up")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(.white.opacity(0.88))
                                        Text("Share")
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 42)
                                }
                                .buttonStyle(.plain)

                                // 6. More Actions Menu
                                Menu {
                                    let count = player.playCount(for: ep.driveId)
                                    if count > 0 {
                                        Button {
                                            player.incrementPlayCount(for: ep.driveId)
                                        } label: {
                                            Label("Add Another Listen (\(count + 1)×)", systemImage: "plus.circle")
                                        }
                                        Button {
                                            player.setPlayCount(0, for: ep.driveId)
                                        } label: {
                                            Label("Mark as Unplayed", systemImage: "circle")
                                        }
                                    } else {
                                        Button {
                                            player.setPlayCount(1, for: ep.driveId)
                                        } label: {
                                            Label("Mark as Listened", systemImage: "checkmark.circle")
                                        }
                                    }

                                    Button {
                                        player.autoNextEnabled.toggle()
                                    } label: {
                                        Label(
                                            player.autoNextEnabled ? "Auto-Play Next: On" : "Auto-Play Next: Off",
                                            systemImage: player.autoNextEnabled ? "repeat.circle.fill" : "repeat.circle"
                                        )
                                    }

                                    Button {
                                        player.skipListenedEnabled.toggle()
                                    } label: {
                                        Label(
                                            player.skipListenedEnabled ? "Skip Listened: On" : "Skip Listened: Off",
                                            systemImage: player.skipListenedEnabled ? "forward.end.circle.fill" : "forward.end.circle"
                                        )
                                    }

                                    Button {
                                        player.restartFromBeginning()
                                    } label: {
                                        Label("Restart from 0:00", systemImage: "arrow.counterclockwise")
                                    }

                                    if let estudiaURL = ep.estudiaURL {
                                        Button {
                                            openURL(estudiaURL)
                                        } label: {
                                            Label("Open in Estudia! Flashcards", systemImage: "graduationcap")
                                        }
                                    }

                                    Divider()

                                    Button {
                                        onOpenSettings()
                                    } label: {
                                        Label("Playback Settings", systemImage: "gearshape")
                                    }
                                } label: {
                                    VStack(spacing: 3) {
                                        Image(systemName: "ellipsis.circle")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(.white.opacity(0.88))
                                        Text("More")
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 42)
                                }
                            }

                            // Expandable Show Notes Drawer (opens BELOW controls so buttons never move)
                            if hasExpandable && isOverviewExpanded {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text("SHOW NOTES")
                                            .font(.caption2.weight(.heavy))
                                            .foregroundStyle(ResonancePalette.cyan)
                                        Spacer()
                                        Button("Hide") {
                                            withAnimation(.easeInOut(duration: 0.2)) {
                                                isOverviewExpanded = false
                                            }
                                        }
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(ResonancePalette.cyan)
                                    }
                                    ScrollView {
                                        VStack(alignment: .leading, spacing: 8) {
                                            if !split.overflow.isEmpty {
                                                ScientificCitationText(text: split.overflow, knownPdbs: ep.pdbs)
                                            }
                                            if !extraNotes.isEmpty && extraNotes != split.overflow {
                                                ScientificCitationText(text: extraNotes, knownPdbs: ep.pdbs)
                                            }
                                        }
                                    }
                                    .frame(maxHeight: 160)
                                }
                                .padding(11)
                                .background(ResonancePalette.background.opacity(0.85))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            }

                            if let notice = offline.lastDownloadNotice {
                                HStack(spacing: 8) {
                                    Image(systemName: "wifi.exclamationmark")
                                        .foregroundStyle(ResonancePalette.amber)
                                    Text(notice)
                                        .font(.caption)
                                        .foregroundStyle(ResonancePalette.amber)
                                    Spacer()
                                    Button {
                                        offline.lastDownloadNotice = nil
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(9)
                                .background(ResonancePalette.amber.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            }

                            if let err = player.errorBanner {
                                Text(err)
                                    .font(.caption)
                                    .foregroundStyle(ResonancePalette.amber)
                            }
                        }
                        .padding(16)
                    }
                    .background(ResonancePalette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 1)
                    )

                    // Paired Debate 1-Tap Companion Card
                    if let paired = companionDebate {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("⚔️ PAIRED DEBATE COMPANION")
                                    .font(.caption2.weight(.heavy))
                                    .foregroundStyle(ResonancePalette.purple)
                                Text(paired.splitTitle.headline)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button("Play Next") {
                                Haptics.light()
                                player.playNext(paired)
                            }
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(ResonancePalette.purple.opacity(0.18))
                            .foregroundStyle(ResonancePalette.purple)
                            .clipShape(Capsule())
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .background(ResonancePalette.card)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(ResonancePalette.purple.opacity(0.32), lineWidth: 1)
                        )
                    }

                    // 1-Tap 1080p Molecular Video / Animated Mechanism / 3D Hero Companion Card
                    let epActionFilms = catalog.actionFilms(for: ep)
                    let epPowersZooms = catalog.powersOfTen(for: ep)
                    let epHeroes = catalog.cinemaHeroes(for: ep)
                    let epMech = catalog.mechanismRig(for: ep)
                    if let film = epActionFilms.first {
                        let extraNote: String = {
                            var bits: [String] = []
                            if !film.pdbs.isEmpty { bits.append(film.pdbs.prefix(3).joined(separator: " / ")) }
                            if epMech != nil { bits.append("36f 3D Rig") }
                            if !epPowersZooms.isEmpty { bits.append("Powers of Ten") }
                            return bits.joined(separator: " · ")
                        }()
                        Button {
                            Haptics.medium()
                            openMolecularViewer(MolecularViewerTarget(kind: .actionFilm(film), driveId: ep.driveId, epNumber: ep.epNumber))
                        } label: {
                            HStack(spacing: 10) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.black)
                                        .frame(width: 76, height: 44)
                                        .overlay {
                                            if let u = film.posterURL {
                                                AsyncImage(url: u) { phase in
                                                    if case .success(let img) = phase {
                                                        img.resizable().scaledToFill()
                                                    }
                                                }
                                            }
                                        }
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 11, weight: .black))
                                        .foregroundStyle(.white)
                                        .padding(6)
                                        .background(Color(hex: "#F43F5E").opacity(0.88))
                                        .clipShape(Circle())
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("🎬 1080p MOLECULAR ACTION FILM · S\(film.season)")
                                        .font(.system(size: 10, weight: .heavy))
                                        .foregroundStyle(Color(hex: "#FB7185"))
                                        .lineLimit(1)
                                    Text(film.shortTitle)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    if !extraNote.isEmpty {
                                        Text(extraNote)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 4)
                                Text("Watch")
                                    .font(.caption2.weight(.heavy))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Color(hex: "#F43F5E"))
                                    .foregroundStyle(.white)
                                    .clipShape(Capsule())
                            }
                            .padding(10)
                            .background(ResonancePalette.card)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(Color(hex: "#F43F5E").opacity(0.48), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    } else if let pot = epPowersZooms.first {
                        Button {
                            Haptics.medium()
                            openMolecularViewer(MolecularViewerTarget(kind: .powersOfTen(pot), driveId: ep.driveId, epNumber: ep.epNumber))
                        } label: {
                            HStack(spacing: 10) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.black)
                                        .frame(width: 76, height: 44)
                                        .overlay {
                                            if let u = pot.posterURL {
                                                AsyncImage(url: u) { phase in
                                                    if case .success(let img) = phase {
                                                        img.resizable().scaledToFill()
                                                    }
                                                }
                                            }
                                        }
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 11, weight: .black))
                                        .foregroundStyle(.white)
                                        .padding(6)
                                        .background(ResonancePalette.purple.opacity(0.9))
                                        .clipShape(Circle())
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("🔭 1080p POWERS OF TEN · \(pot.span)")
                                        .font(.system(size: 10, weight: .heavy))
                                        .foregroundStyle(ResonancePalette.purple)
                                        .lineLimit(1)
                                    Text("\(pot.organ) — \(pot.title)")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                Text("Watch")
                                    .font(.caption2.weight(.heavy))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(ResonancePalette.purple)
                                    .foregroundStyle(.white)
                                    .clipShape(Capsule())
                            }
                            .padding(10)
                            .background(ResonancePalette.card)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(ResonancePalette.purple.opacity(0.48), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    } else if let mech = epMech {
                        Button {
                            Haptics.medium()
                            openMolecularViewer(MolecularViewerTarget(kind: .mechanism(mech), driveId: ep.driveId, epNumber: ep.epNumber))
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("🧪 LIVE 36-FRAME ANIMATED MECHANISM")
                                        .font(.caption2.weight(.heavy))
                                        .foregroundStyle(ResonancePalette.amber)
                                    Text("\(mech.shortName) · \(mech.pdbs.joined(separator: " / "))")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text("Spin 3D")
                                    .font(.caption2.weight(.heavy))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(ResonancePalette.amber)
                                    .foregroundStyle(.black)
                                    .clipShape(Capsule())
                            }
                            .padding(12)
                            .background(ResonancePalette.card)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(ResonancePalette.amber.opacity(0.45), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    } else if let topHero = epHeroes.first {
                        Button {
                            Haptics.medium()
                            openMolecularViewer(MolecularViewerTarget(
                                kind: .hero(slug: topHero.slug, label: topHero.shortLabel, isShowcase: topHero.isShowcase),
                                driveId: ep.driveId,
                                epNumber: ep.epNumber
                            ))
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(topHero.isShowcase ? "🧱 80 NM ORGANELLE SHOWCASE · AUDIO SYNCED" : "⚛️ MOLECULAR HERO · AUDIO SYNCED")
                                        .font(.caption2.weight(.heavy))
                                        .foregroundStyle(ResonancePalette.cyan)
                                    Text(epHeroes.count > 1 ? "\(topHero.shortLabel) +\(epHeroes.count - 1) more" : topHero.shortLabel)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text("Spin 3D")
                                    .font(.caption2.weight(.heavy))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(ResonancePalette.cyan)
                                    .foregroundStyle(.black)
                                    .clipShape(Capsule())
                            }
                            .padding(12)
                            .background(ResonancePalette.card)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(ResonancePalette.cyan.opacity(0.42), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    } else {
                        let hasPdbs = !ep.pdbs.isEmpty
                        Button {
                            Haptics.medium()
                            openMolecularViewer(catalog.defaultMolecularTarget(for: ep))
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(hasPdbs ? "🧬 3D PDB MOLECULAR STAGE" : "✨ MOLECULAR CINEMA STUDIO")
                                        .font(.caption2.weight(.heavy))
                                        .foregroundStyle(hasPdbs ? ResonancePalette.emerald : ResonancePalette.cyan)
                                    Text(hasPdbs ? ep.pdbs.prefix(4).map(\.id).joined(separator: " · ") : "100+ Films · Powers of Ten · 3D Atlas")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text(hasPdbs ? "Spin 3D" : "Explore")
                                    .font(.caption2.weight(.heavy))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(hasPdbs ? ResonancePalette.emerald : ResonancePalette.cyan)
                                    .foregroundStyle(.black)
                                    .clipShape(Capsule())
                            }
                            .padding(12)
                            .background(ResonancePalette.card)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke((hasPdbs ? ResonancePalette.emerald : ResonancePalette.cyan).opacity(0.35), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    // Minimalistic Single-Row Companion Bar (keeps every feature without multi-row pill clutter)
                    let calcs = catalog.workedCalculations(for: ep.driveId)
                    let epGraph = catalog.molecularGraph(for: ep.driveId)
                    let epMoments = player.moments(for: ep.driveId)
                    let hasGraph = (epGraph?.totalItemCount ?? 0) > 0
                    let hasResearch = ep.trial != nil || !ep.sources.isEmpty || !ep.pdbs.isEmpty || !calcs.isEmpty

                    NowPlayingDrawerBar(
                        openDrawer: openDrawer,
                        hasGraph: hasGraph,
                        hasResearch: hasResearch,
                        researchTitle: ep.trial != nil ? "Dossier" : "Sources",
                        hasMoments: !epMoments.isEmpty,
                        onSelect: { target in
                            selectDrawer(target, for: ep, calculations: calcs)
                        },
                        onSaveMoment: {
                            captureCurrentMoment(for: ep)
                        }
                    )

                    // 1-Tap Moment Saved Toast (tap to add a note right away)
                    if let saved = recentlySavedMoment, saved.driveId == ep.driveId {
                        HStack(spacing: 8) {
                            Image(systemName: "bookmark.fill")
                                .foregroundStyle(ResonancePalette.amber)
                            Text("Moment saved at \(saved.formattedTimestamp)")
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.white)
                            Spacer()
                            Button("Add Note") {
                                editingMoment = player.savedMoments.first(where: { $0.id == saved.id }) ?? saved
                                recentlySavedMoment = nil
                            }
                            .font(.caption2.weight(.heavy))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(ResonancePalette.amber.opacity(0.2))
                            .foregroundStyle(ResonancePalette.amber)
                            .clipShape(Capsule())
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(ResonancePalette.card)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(ResonancePalette.amber.opacity(0.45), lineWidth: 1))
                    }

                    // Selected Companion Drawer Body (or Interactive Up Next Queue Preview)
                    switch openDrawer {
                    case .none:
                        if let next = player.upNextEpisode {
                            HStack(spacing: 11) {
                                Button {
                                    Haptics.selection()
                                    showQueueSheet = true
                                } label: {
                                    HStack(spacing: 11) {
                                        EpisodeCoverArtwork(
                                            hubSlug: next.primaryHub,
                                            urlString: next.coverUrl,
                                            accent: Color(hex: next.accentHex),
                                            size: 44,
                                            cornerRadius: 9
                                        )
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 5) {
                                                Text(player.manualQueue.isEmpty ? "UP NEXT" : "UP NEXT · \(player.manualQueue.count) QUEUED")
                                                    .font(.caption2.weight(.heavy))
                                                    .foregroundStyle(ResonancePalette.cyan)
                                                if player.autoNextEnabled && player.isUpNextPrebuffered {
                                                    Circle()
                                                        .fill(ResonancePalette.emerald)
                                                        .frame(width: 6, height: 6)
                                                    Text("Ready")
                                                        .font(.caption2.weight(.semibold))
                                                        .foregroundStyle(ResonancePalette.emerald)
                                                }
                                            }
                                            Text(next.splitTitle.headline)
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            Text("\(next.channelTitle) · \(next.formattedDuration) · Tap for Queue")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                                .buttonStyle(.plain)

                                Button {
                                    Haptics.light()
                                    player.playNextEpisode()
                                } label: {
                                    Image(systemName: "play.fill")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .frame(width: 34, height: 34)
                                        .background(Color.white.opacity(0.10))
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(12)
                            .background(ResonancePalette.card)
                            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .stroke(Color.white.opacity(0.07), lineWidth: 1)
                            )
                        }

                    case .graph:
                        if let epGraph {
                            EpisodeWordGraphDrawer(
                                episode: ep,
                                graph: epGraph,
                                catalog: catalog,
                                onSeekTimestamp: { sec in
                                    Haptics.light()
                                    player.seek(to: sec)
                                    if !player.isPlaying { player.play() }
                                },
                                onSwitchEpisode: { bridgedEp in
                                    Haptics.medium()
                                    player.loadEpisode(bridgedEp, autoPlay: true)
                                },
                                onOpenMolecularTarget: { target in
                                    Haptics.medium()
                                    openMolecularViewer(target)
                                }
                            )
                        }

                    case .research:
                        researchDrawerContainer(for: ep, calculations: calcs)

                    case .transcript:
                        transcriptDrawer(for: ep)

                    case .study:
                        studyDrawerContainer(for: ep, moments: epMoments)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 28)
                .onChange(of: ep.driveId) { _, newId in
                    isOverviewExpanded = false
                    markedListenedBannerDriveId = nil
                    quizSelections = [:]
                    transcriptDoc = nil
                    if openDrawer == .graph && (catalog.molecularGraph(for: newId)?.totalItemCount ?? 0) == 0 {
                        openDrawer = .none
                    }
                    if openDrawer == .research {
                        let newCalcs = catalog.workedCalculations(for: newId)
                        let hasAny = ep.trial != nil || !ep.sources.isEmpty || !ep.pdbs.isEmpty || !newCalcs.isEmpty
                        if !hasAny {
                            openDrawer = .none
                        } else {
                            syncResearchSubTab(for: ep, calculations: newCalcs)
                        }
                    }
                    if openDrawer == .transcript || openDrawer == .study {
                        Task { await loadTranscriptIfNeeded(driveId: newId) }
                    }
                }
            } else {
                VStack(spacing: 14) {
                    ProgressView().tint(ResonancePalette.cyan)
                    Text(catalog.isSyncing ? "Loading Deep Dive catalog..." : "Pick an episode from Browse to start listening")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if !catalog.isSyncing {
                        Button("Browse Episodes", action: onJumpToBrowse)
                            .font(.subheadline.weight(.bold))
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(ResonancePalette.cyan)
                            .foregroundStyle(.black)
                            .clipShape(Capsule())
                            .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 360)
            }
        }
        .background(ResonancePalette.background.ignoresSafeArea())
        .navigationTitle("Now Playing")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    Haptics.light()
                    onPlayRandom()
                } label: {
                    Label("Surprise Me", systemImage: "shuffle")
                        .labelStyle(.titleAndIcon)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(ResonancePalette.cyan)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Haptics.selection()
                    showQueueSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "list.bullet.indent")
                        if !player.manualQueue.isEmpty {
                            Text("\(player.manualQueue.count)")
                                .font(.caption2.monospacedDigit().weight(.heavy))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(ResonancePalette.cyan)
                                .foregroundStyle(.black)
                                .clipShape(Capsule())
                        }
                    }
                    .foregroundStyle(.white.opacity(0.9))
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Haptics.light()
                    onOpenSettings()
                } label: {
                    Image(systemName: "gearshape")
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .sheet(isPresented: $showSpeedSheet) {
            PlaybackSpeedSheet(player: player)
                .presentationDetents([.height(315)])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showSleepSheet) {
            SleepTimerSheet(player: player)
                .presentationDetents([.height(370)])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showQueueSheet) {
            QueueSheetView(player: player)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $editingMoment) { moment in
            MomentNoteSheet(moment: moment) { newNote in
                player.updateMomentNote(id: moment.id, note: newNote)
            }
            .presentationDetents([.medium])
        }
    }

    // MARK: - Helpers & Top Download Control

    private var sleepShortLabel: String {
        if let rem = player.sleepRemainingSeconds {
            return TimeFormatter.clock(Double(rem))
        }
        if player.sleepTimer == .endOfEpisode {
            return "End Ep"
        }
        return "Sleep"
    }

    private func formatSpeed(_ rate: Float) -> String {
        if abs(rate - rate.rounded()) < 0.01 {
            return String(format: "%.0f×", rate)
        }
        if abs(rate * 10 - (rate * 10).rounded()) < 0.01 {
            return String(format: "%.1f×", rate)
        }
        return String(format: "%.2f×", rate)
    }

    @ViewBuilder
    private func downloadTopButton(for ep: PodcastEpisode) -> some View {
        Button {
            Haptics.light()
            Task { await offline.toggleOfflineDownload(for: ep) }
        } label: {
            if let pct = offline.activeDownloads[ep.driveId] {
                HStack(spacing: 4) {
                    DownloadProgressRing(progress: pct, size: 22)
                    Text("\(Int((pct * 100).rounded()))%")
                        .font(.caption2.monospacedDigit().weight(.bold))
                        .foregroundStyle(ResonancePalette.cyan)
                }
            } else if offline.isSavedOffline(ep.driveId) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(ResonancePalette.emerald)
            } else {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 20))
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(offline.isSavedOffline(ep.driveId) ? "Remove Offline Download" : "Download Episode")
    }

    // MARK: - Drawer Subviews

    private func selectDrawer(_ target: StudyDrawer, for ep: PodcastEpisode, calculations: [WorkedCalculation]) {
        Haptics.selection()
        if openDrawer == target {
            openDrawer = .none
            return
        }
        openDrawer = target
        if target == .research {
            syncResearchSubTab(for: ep, calculations: calculations)
        }
        if target == .transcript || target == .study {
            Task { await loadTranscriptIfNeeded(driveId: ep.driveId) }
        }
    }

    private func syncResearchSubTab(for ep: PodcastEpisode, calculations: [WorkedCalculation]) {
        var available: [ResearchSubTab] = []
        if ep.trial != nil { available.append(.dossier) }
        if !ep.sources.isEmpty || !ep.pdbs.isEmpty { available.append(.sources) }
        if !calculations.isEmpty { available.append(.math) }
        if !available.contains(researchSubTab), let first = available.first {
            researchSubTab = first
        }
    }

    @ViewBuilder
    private func researchDrawerContainer(for ep: PodcastEpisode, calculations: [WorkedCalculation]) -> some View {
        let hasDossier = ep.trial != nil
        let hasSources = !ep.sources.isEmpty || !ep.pdbs.isEmpty
        let hasMath = !calculations.isEmpty
        let tabCount = (hasDossier ? 1 : 0) + (hasSources ? 1 : 0) + (hasMath ? 1 : 0)

        VStack(alignment: .leading, spacing: 10) {
            if tabCount > 1 {
                Picker("Research", selection: $researchSubTab) {
                    if hasDossier { Text("Dossier").tag(ResearchSubTab.dossier) }
                    if hasSources { Text("Sources & PDB").tag(ResearchSubTab.sources) }
                    if hasMath { Text("Math (\(calculations.count))").tag(ResearchSubTab.math) }
                }
                .pickerStyle(.segmented)
            }

            switch researchSubTab {
            case .dossier:
                if let tr = ep.trial {
                    TrialDossierView(episode: ep, dossier: tr)
                } else if hasSources {
                    sourcesAndPdbDrawer(for: ep)
                } else if hasMath {
                    workedMathDrawer(for: ep, calculations: calculations)
                }
            case .sources:
                if hasSources {
                    sourcesAndPdbDrawer(for: ep)
                } else if let tr = ep.trial {
                    TrialDossierView(episode: ep, dossier: tr)
                } else if hasMath {
                    workedMathDrawer(for: ep, calculations: calculations)
                }
            case .math:
                if hasMath {
                    workedMathDrawer(for: ep, calculations: calculations)
                } else if hasSources {
                    sourcesAndPdbDrawer(for: ep)
                } else if let tr = ep.trial {
                    TrialDossierView(episode: ep, dossier: tr)
                }
            }
        }
    }

    private func studyDrawerContainer(for ep: PodcastEpisode, moments: [AudioMoment]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Study", selection: $studySubTab) {
                Text("Recap").tag(StudySubTab.recap)
                Text("Quiz").tag(StudySubTab.quiz)
                Text(moments.isEmpty ? "Moments" : "Moments (\(moments.count))").tag(StudySubTab.moments)
            }
            .pickerStyle(.segmented)

            switch studySubTab {
            case .recap:
                recapAndVocabDrawer(for: ep)
            case .quiz:
                quizDrawer(for: ep)
            case .moments:
                if moments.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "bookmark")
                            .foregroundStyle(ResonancePalette.amber)
                        Text("No saved moments for this episode yet.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Save Now") {
                            captureCurrentMoment(for: ep)
                        }
                        .font(.caption2.weight(.heavy))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(ResonancePalette.amber.opacity(0.2))
                        .foregroundStyle(ResonancePalette.amber)
                        .clipShape(Capsule())
                        .buttonStyle(.plain)
                    }
                    .padding(14)
                    .background(ResonancePalette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                } else {
                    episodeMomentsDrawer(for: ep, moments: moments)
                }
            }
        }
    }

    private func captureCurrentMoment(for ep: PodcastEpisode, turn: TranscriptTurn? = nil) {
        Haptics.success()
        let sec = turn?.startTime ?? player.clock.currentTime
        let matchedTurn: TranscriptTurn? = turn ?? transcriptDoc?.transcript?.first(where: {
            sec >= $0.startTime && sec <= $0.endTime
        })
        let saved = player.captureMoment(
            for: ep,
            at: sec,
            speaker: matchedTurn?.speaker,
            excerpt: matchedTurn?.text
        )
        recentlySavedMoment = saved
        Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            await MainActor.run {
                if recentlySavedMoment?.id == saved.id {
                    recentlySavedMoment = nil
                }
            }
        }
    }

    private func workedMathDrawer(for ep: PodcastEpisode, calculations: [WorkedCalculation]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("WORKED MATH & SPOKEN CALCULATIONS (\(calculations.count))")
                .font(.caption2.weight(.heavy))
                .foregroundStyle(ResonancePalette.purple)

            ForEach(calculations) { calc in
                WorkedCalculationCard(
                    calculation: calc,
                    knownPdbs: ep.pdbs,
                    onJumpToTimestamp: { sec in
                        player.seek(to: sec)
                        if !player.isPlaying { player.play() }
                    }
                )
            }
        }
        .padding(14)
        .background(ResonancePalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(ResonancePalette.purple.opacity(0.32), lineWidth: 1))
    }

    private func episodeMomentsDrawer(for ep: PodcastEpisode, moments: [AudioMoment]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("SAVED MOMENTS (\(moments.count))")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(ResonancePalette.amber)
                Spacer()
                Button {
                    captureCurrentMoment(for: ep)
                } label: {
                    Label("Add Current", systemImage: "plus")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(ResonancePalette.amber)
                }
                .buttonStyle(.plain)
            }

            ForEach(moments) { m in
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 8) {
                        Button {
                            Haptics.light()
                            player.seek(to: m.timestampSeconds)
                            if !player.isPlaying { player.play() }
                        } label: {
                            Label(m.formattedTimestamp, systemImage: "play.fill")
                                .font(.caption2.monospacedDigit().weight(.heavy))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(ResonancePalette.amber.opacity(0.2))
                                .foregroundStyle(ResonancePalette.amber)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        if let spk = m.speaker, !spk.isEmpty {
                            Text(spk)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(ResonancePalette.cyan)
                        }

                        Spacer()

                        Button {
                            editingMoment = m
                        } label: {
                            Image(systemName: "square.and.pencil")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)

                        ShareLink(item: m.formattedExportText(shareURL: ep.shareURL)) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)

                        Button {
                            Haptics.light()
                            player.deleteMoment(id: m.id)
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption)
                                .foregroundStyle(.red.opacity(0.8))
                        }
                        .buttonStyle(.plain)
                    }

                    if let excerpt = m.excerpt, !excerpt.isEmpty {
                        Text("“\(excerpt)”")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.92))
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let note = m.note, !note.isEmpty {
                        Text("Note: \(note)")
                            .font(.caption)
                            .foregroundStyle(ResonancePalette.amber)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ResonancePalette.background)
                .clipShape(RoundedRectangle(cornerRadius: 11))
            }
        }
        .padding(14)
        .background(ResonancePalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(ResonancePalette.amber.opacity(0.32), lineWidth: 1))
    }

    private func loadTranscriptIfNeeded(driveId: String) async {
        guard transcriptDoc?.driveId != driveId else { return }
        isLoadingTranscript = true
        let doc = await catalog.fetchTranscript(for: driveId)
        transcriptDoc = doc
        isLoadingTranscript = false
    }

    private func sourcesAndPdbDrawer(for ep: PodcastEpisode) -> some View {
        let epActionFilms = catalog.actionFilms(for: ep)
        let epPowersZooms = catalog.powersOfTen(for: ep)
        let epHeroes = catalog.cinemaHeroes(for: ep)
        let epMech = catalog.mechanismRig(for: ep)
        let allPdbIds = ep.pdbs.map(\.id)

        return VStack(alignment: .leading, spacing: 12) {
            if !epActionFilms.isEmpty || !epPowersZooms.isEmpty || epMech != nil || !epHeroes.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("1080p MOLECULAR VIDEOS, 3D HEROES & ANIMATED MECHANISMS")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(ResonancePalette.cyan)

                    FlowLayout(horizontalSpacing: 7, verticalSpacing: 7) {
                        ForEach(epActionFilms) { film in
                            Button {
                                Haptics.medium()
                                openMolecularViewer(MolecularViewerTarget(kind: .actionFilm(film), driveId: ep.driveId, epNumber: ep.epNumber))
                            } label: {
                                Text("🎬 1080p: \(film.compactChipTitle)")
                                    .font(.caption2.weight(.heavy))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Color(hex: "#F43F5E").opacity(0.22))
                                    .foregroundStyle(Color(hex: "#FB7185"))
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(Color(hex: "#F43F5E").opacity(0.55), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                        ForEach(epPowersZooms) { pot in
                            Button {
                                Haptics.medium()
                                openMolecularViewer(MolecularViewerTarget(kind: .powersOfTen(pot), driveId: ep.driveId, epNumber: ep.epNumber))
                            } label: {
                                Text("🔭 1080p: \(pot.organ)")
                                    .font(.caption2.weight(.heavy))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(ResonancePalette.purple.opacity(0.22))
                                    .foregroundStyle(ResonancePalette.purple)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(ResonancePalette.purple.opacity(0.55), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                        if let mech = epMech {
                            Button {
                                Haptics.medium()
                                openMolecularViewer(MolecularViewerTarget(kind: .mechanism(mech), driveId: ep.driveId, epNumber: ep.epNumber))
                            } label: {
                                Text("🧪 \(mech.shortName)")
                                    .font(.caption2.weight(.heavy))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(ResonancePalette.amber.opacity(0.22))
                                    .foregroundStyle(ResonancePalette.amber)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(ResonancePalette.amber.opacity(0.55), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                        ForEach(epHeroes) { hero in
                            Button {
                                Haptics.medium()
                                openMolecularViewer(MolecularViewerTarget(
                                    kind: .hero(slug: hero.slug, label: hero.shortLabel, isShowcase: hero.isShowcase),
                                    driveId: ep.driveId,
                                    epNumber: ep.epNumber
                                ))
                            } label: {
                                Text("\(hero.isShowcase ? "🧱 80nm" : "⚛️ Hero"): \(hero.shortLabel)")
                                    .font(.caption2.weight(.heavy))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(ResonancePalette.cyan.opacity(0.20))
                                    .foregroundStyle(ResonancePalette.cyan)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(ResonancePalette.cyan.opacity(0.52), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ResonancePalette.cyan.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(ResonancePalette.cyan.opacity(0.28), lineWidth: 1))
            }

            if !ep.pdbs.isEmpty {
                Text("1-ÅNGSTRÖM RCSB PDB STRUCTURES (\(ep.pdbs.count))")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(ResonancePalette.cyan)

                ForEach(ep.pdbs) { p in
                    let hasMem = catalog.hasBilayer(pdbId: p.id)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text("PDB \(p.id)")
                                .font(.caption.monospaced().weight(.black))
                                .foregroundStyle(ResonancePalette.cyan)
                            if hasMem {
                                Text("🧱 Bilayer")
                                    .font(.system(size: 10, weight: .heavy))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(ResonancePalette.amber.opacity(0.18))
                                    .foregroundStyle(ResonancePalette.amber)
                                    .clipShape(Capsule())
                            }
                            Spacer()
                            let meta = [p.method, p.res].compactMap { $0 }.joined(separator: " · ")
                            if !meta.isEmpty {
                                Text(meta)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if let t = p.title, !t.isEmpty {
                            Text(t).font(.caption).foregroundStyle(.white)
                        }
                        FlowLayout(horizontalSpacing: 10, verticalSpacing: 6) {
                            Button {
                                Haptics.medium()
                                openMolecularViewer(MolecularViewerTarget(
                                    kind: .pdb(id: p.id, allPdbs: allPdbIds, title: ep.splitTitle.headline),
                                    driveId: ep.driveId,
                                    epNumber: ep.epNumber
                                ))
                            } label: {
                                Text(hasMem ? "🧱 Spin + Bilayer" : "🧬 Spin 3D")
                                    .font(.caption2.weight(.heavy))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(ResonancePalette.emerald.opacity(0.22))
                                    .foregroundStyle(ResonancePalette.emerald)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(ResonancePalette.emerald.opacity(0.5), lineWidth: 1))
                            }
                            .buttonStyle(.plain)

                            Button {
                                Haptics.medium()
                                openMolecularViewer(MolecularViewerTarget(
                                    kind: .pocketLab(pdbId: p.id, title: ep.splitTitle.headline, pH: nil, viscosityCp: nil),
                                    driveId: ep.driveId,
                                    epNumber: ep.epNumber
                                ))
                            } label: {
                                Text("🧲 Feel Forces (pH & η)")
                                    .font(.caption2.weight(.heavy))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(ResonancePalette.amber.opacity(0.22))
                                    .foregroundStyle(ResonancePalette.amber)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(ResonancePalette.amber.opacity(0.55), lineWidth: 1))
                            }
                            .buttonStyle(.plain)

                            if let u = p.rcsbEntryURL {
                                Link("RCSB ↗", destination: u)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(ResonancePalette.cyan)
                            }
                            if let m = p.molStar3DURL {
                                Link("Mol* ↗", destination: m)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(Color(hex: "#7DD3FC"))
                            }
                            if let paper = p.paperURL {
                                Link("Paper ↗", destination: paper)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(ResonancePalette.amber)
                            }
                        }
                    }
                    .padding(10)
                    .background(ResonancePalette.background)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }

            if !ep.sources.isEmpty {
                Text("PRIMARY LITERATURE & REGISTRIES (\(ep.sources.count))")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(ResonancePalette.amber)

                ForEach(ep.sources) { src in
                    VStack(alignment: .leading, spacing: 5) {
                        if let uStr = src.url, let u = URL(string: uStr) {
                            Link(destination: u) {
                                Text("\(src.title) ↗")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .multilineTextAlignment(.leading)
                            }
                        } else {
                            Text(src.title)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                        }
                        if let det = src.detail, !det.isEmpty {
                            ScientificCitationText(text: det, knownPdbs: ep.pdbs)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ResonancePalette.background)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
        }
        .padding(14)
        .background(ResonancePalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }

    private func transcriptDrawer(for ep: PodcastEpisode) -> some View {
        let turns = (transcriptDoc?.transcript ?? []).filter {
            transcriptQuery.trimmingCharacters(in: .whitespaces).isEmpty
                || $0.text.localizedCaseInsensitiveContains(transcriptQuery)
                || $0.speaker.localizedCaseInsensitiveContains(transcriptQuery)
        }

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("SYNCHRONIZED TRANSCRIPT")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(ResonancePalette.cyan)
                Spacer()
                Button {
                    Haptics.selection()
                    followTranscript.toggle()
                } label: {
                    Text(followTranscript ? "Auto-Scroll: On" : "Auto-Scroll: Off")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(followTranscript ? ResonancePalette.cyan.opacity(0.18) : ResonancePalette.background)
                        .foregroundStyle(followTranscript ? ResonancePalette.cyan : .secondary)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Search dialogue...", text: $transcriptQuery)
                    .textFieldStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.white)
                if !transcriptQuery.isEmpty {
                    Button {
                        transcriptQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
            .background(ResonancePalette.background)
            .clipShape(RoundedRectangle(cornerRadius: 9))

            if isLoadingTranscript {
                ProgressView("Loading transcript...")
                    .font(.caption)
                    .tint(ResonancePalette.cyan)
                    .padding(.vertical, 20)
            } else if turns.isEmpty {
                ScientificCitationText(text: ep.description, knownPdbs: ep.pdbs)
            } else {
                SynchronizedTranscriptList(
                    turns: turns,
                    clock: player.clock,
                    followTranscript: followTranscript,
                    onJumpToTime: { startSec in
                        Haptics.light()
                        player.seek(to: startSec)
                        if !player.isPlaying { player.play() }
                    },
                    onBookmarkTurn: { turn in
                        captureCurrentMoment(for: ep, turn: turn)
                    }
                )
            }
        }
        .padding(14)
        .background(ResonancePalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }

    private func recapAndVocabDrawer(for ep: PodcastEpisode) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if isLoadingTranscript {
                ProgressView("Loading study recap...").tint(ResonancePalette.amber)
            } else if let kit = transcriptDoc?.teenKit {
                if let tldr = kit.tldr, !tldr.isEmpty {
                    Text("BIG PICTURE SUMMARY")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(ResonancePalette.cyan)
                    Text(tldr).font(.footnote.weight(.medium)).foregroundStyle(.white)
                }
                if let why = kit.whyItMatters, !why.isEmpty {
                    Text("Why it matters: \(why)")
                        .font(.caption)
                        .foregroundStyle(ResonancePalette.amber)
                }
                if let takeaways = kit.keyTakeaways, !takeaways.isEmpty {
                    Text("KEY TAKEAWAYS")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(ResonancePalette.emerald)
                    ForEach(Array(takeaways.enumerated()), id: \.offset) { idx, item in
                        Text("\(idx + 1). \(item)")
                            .font(.caption)
                            .foregroundStyle(.white)
                    }
                }
                if let vocab = kit.vocab, !vocab.isEmpty {
                    Text("KEY TERMS")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(ResonancePalette.amber)
                    ForEach(vocab) { v in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(v.term).font(.caption.weight(.bold)).foregroundStyle(ResonancePalette.amber)
                            Text(v.meaning).font(.caption).foregroundStyle(Color(white: 0.86))
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(ResonancePalette.background)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                    }
                }
            } else {
                ScientificCitationText(text: ep.description, knownPdbs: ep.pdbs)
            }
        }
        .padding(14)
        .background(ResonancePalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }

    private func quizDrawer(for ep: PodcastEpisode) -> some View {
        let questions = transcriptDoc?.teenKit?.quiz ?? []
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("KNOWLEDGE CHECK")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(ResonancePalette.purple)
                Spacer()
                if let estudiaURL = ep.estudiaURL {
                    Link(destination: estudiaURL) {
                        Label("Estudia! Deck", systemImage: "graduationcap.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(ResonancePalette.amber)
                    }
                }
            }

            if isLoadingTranscript {
                ProgressView("Loading quiz...").tint(ResonancePalette.purple)
            } else if questions.isEmpty {
                Text("No quiz items attached to this episode yet — tap Estudia! Deck above for the 7,600+ Q&A flashcard collection.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(questions.enumerated()), id: \.offset) { qIdx, q in
                    let picked = quizSelections[qIdx]
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Q\(qIdx + 1). \(q.question)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)

                        ForEach(Array(q.options.enumerated()), id: \.offset) { oIdx, opt in
                            let isCorrect = oIdx == q.correctIndex
                            let isPicked = picked == oIdx
                            Button {
                                Haptics.selection()
                                quizSelections[qIdx] = oIdx
                            } label: {
                                Text(opt)
                                    .font(.caption)
                                    .padding(9)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(
                                        picked == nil
                                            ? ResonancePalette.background
                                            : (isCorrect ? ResonancePalette.emerald.opacity(0.22) : (isPicked ? Color.red.opacity(0.22) : ResonancePalette.background))
                                    )
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9).stroke(
                                            picked != nil && isCorrect ? ResonancePalette.emerald : ResonancePalette.border,
                                            lineWidth: 1
                                        )
                                    )
                            }
                            .buttonStyle(.plain)
                        }

                        if let picked, let exp = q.explanation, !exp.isEmpty {
                            Text("\(picked == q.correctIndex ? "✓ Correct — " : "💡 Note — ")\(exp)")
                                .font(.caption2)
                                .foregroundStyle(picked == q.correctIndex ? ResonancePalette.emerald : ResonancePalette.amber)
                        }
                    }
                    .padding(10)
                    .background(ResonancePalette.cardElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
        }
        .padding(14)
        .background(ResonancePalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }
}

// MARK: - Playback Speed Sheet (Fine 0.05× / 0.1× Control + Quick Presets)

private struct PlaybackSpeedSheet: View {
    @ObservedObject var player: AudioPlayerEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Text("Playback Speed")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                Spacer()
                Button("Done") { dismiss() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ResonancePalette.cyan)
            }

            HStack(spacing: 24) {
                Button {
                    Haptics.selection()
                    player.playbackRate = max(0.5, player.playbackRate - 0.1)
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(.white.opacity(0.85))
                }
                .buttonStyle(.plain)

                Text(String(format: "%.2f×", player.playbackRate))
                    .font(.system(size: 34, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(ResonancePalette.cyan)
                    .frame(minWidth: 112)

                Button {
                    Haptics.selection()
                    player.playbackRate = min(3.0, player.playbackRate + 0.1)
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(.white.opacity(0.85))
                }
                .buttonStyle(.plain)
            }

            Slider(
                value: Binding(
                    get: { Double(player.playbackRate) },
                    set: { player.playbackRate = Float(($0 * 20).rounded() / 20) }
                ),
                in: 0.5...3.0,
                step: 0.05
            )
            .tint(ResonancePalette.cyan)

            FlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(AudioPlayerEngine.quickSpeedPresets, id: \.self) { preset in
                    let selected = abs(player.playbackRate - preset) < 0.02
                    Button {
                        Haptics.selection()
                        player.playbackRate = preset
                    } label: {
                        Text(String(format: "%g×", preset))
                            .font(.caption.monospacedDigit().weight(.heavy))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(selected ? ResonancePalette.cyan : ResonancePalette.card)
                            .foregroundStyle(selected ? .black : .white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(ResonancePalette.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}

// MARK: - Sleep Timer Sheet (5m–60m, End of Episode, +5m Extend & Gentle Fade)

private struct SleepTimerSheet: View {
    @ObservedObject var player: AudioPlayerEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sleep Timer")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                    Text("Gently fades audio out over the final 5 seconds.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ResonancePalette.cyan)
            }

            if let rem = player.sleepRemainingSeconds {
                HStack {
                    Label("Pausing in \(TimeFormatter.clock(Double(rem)))", systemImage: "moon.zzz.fill")
                        .font(.subheadline.monospacedDigit().weight(.bold))
                        .foregroundStyle(ResonancePalette.amber)
                    Spacer()
                    Button("+5 min") {
                        Haptics.light()
                        player.extendSleepTimer(byMinutes: 5)
                    }
                    .font(.caption.weight(.heavy))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(ResonancePalette.amber.opacity(0.2))
                    .foregroundStyle(ResonancePalette.amber)
                    .clipShape(Capsule())
                    .buttonStyle(.plain)
                }
                .padding(12)
                .background(ResonancePalette.card)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 9) {
                ForEach(AudioPlayerEngine.SleepTimerOption.allCases) { opt in
                    let active = player.sleepTimer == opt
                    Button {
                        Haptics.selection()
                        player.sleepTimer = opt
                        if opt != .off { dismiss() }
                    } label: {
                        Text(opt.rawValue)
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(active ? ResonancePalette.amber : ResonancePalette.card)
                            .foregroundStyle(active ? .black : .white)
                            .clipShape(RoundedRectangle(cornerRadius: 11))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(ResonancePalette.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}

// MARK: - Isolated Clock-Observing Subviews (Zero Full-Screen Redraws Per Second!)

private struct PlayerScrubberBar: View {
    @ObservedObject var clock: PlaybackClock
    let isBuffering: Bool
    let accent: Color
    let onSeek: (Double) -> Void

    @State private var isScrubbing: Bool = false
    @State private var scrubSeconds: Double = 0

    var body: some View {
        let shownTime = isScrubbing ? scrubSeconds : clock.currentTime
        let total = max(60, clock.duration)
        VStack(spacing: 4) {
            Slider(
                value: Binding(
                    get: { shownTime },
                    set: { newVal in
                        isScrubbing = true
                        scrubSeconds = newVal
                    }
                ),
                in: 0...total,
                onEditingChanged: { editing in
                    if !editing {
                        onSeek(scrubSeconds)
                        isScrubbing = false
                    }
                }
            )
            .tint(accent)

            HStack {
                Text(TimeFormatter.clock(shownTime))
                Spacer()
                if isBuffering {
                    Text("Buffering...")
                        .foregroundStyle(ResonancePalette.cyan)
                }
                Spacer()
                Text("-\(TimeFormatter.clock(max(0, total - shownTime)))")
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }
}

private struct SynchronizedTranscriptList: View {
    let turns: [TranscriptTurn]
    @ObservedObject var clock: PlaybackClock
    let followTranscript: Bool
    let onJumpToTime: (Double) -> Void
    let onBookmarkTurn: (TranscriptTurn) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(turns) { turn in
                        let active = clock.currentTime >= turn.startTime && clock.currentTime < turn.endTime
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(turn.speaker)
                                    .font(.caption2.weight(.heavy))
                                    .foregroundStyle(active ? ResonancePalette.cyan : ResonancePalette.amber)
                                Spacer()
                                Text(TimeFormatter.clock(turn.startTime))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Button {
                                    onBookmarkTurn(turn)
                                } label: {
                                    Image(systemName: "bookmark")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(ResonancePalette.amber.opacity(0.85))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Save Moment")
                            }
                            Button {
                                onJumpToTime(turn.startTime)
                            } label: {
                                Text(turn.text)
                                    .font(.footnote)
                                    .foregroundStyle(.white)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(active ? ResonancePalette.cyan.opacity(0.16) : ResonancePalette.background)
                        .clipShape(RoundedRectangle(cornerRadius: 11))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11)
                                .stroke(active ? ResonancePalette.cyan : ResonancePalette.border, lineWidth: 1)
                        )
                        .id(turn.id)
                    }
                }
            }
            .frame(height: 360)
            .onChange(of: Int(clock.currentTime / 3)) { _, _ in
                guard followTranscript,
                      let activeTurn = turns.first(where: { clock.currentTime >= $0.startTime && clock.currentTime < $0.endTime }) else { return }
                withAnimation(.easeInOut(duration: 0.25)) {
                    proxy.scrollTo(activeTurn.id, anchor: .center)
                }
            }
        }
    }
}

// MARK: - Minimalistic Single-Row Companion Bar (Now Playing)

private struct NowPlayingDrawerBar: View {
    let openDrawer: NowPlayingView.StudyDrawer
    let hasGraph: Bool
    let hasResearch: Bool
    let researchTitle: String
    let hasMoments: Bool
    let onSelect: (NowPlayingView.StudyDrawer) -> Void
    let onSaveMoment: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 3) {
                if hasGraph {
                    segmentButton(.graph, label: "Graph", accent: ResonancePalette.cyan)
                }
                if hasResearch {
                    segmentButton(.research, label: researchTitle, accent: ResonancePalette.cyan)
                }
                segmentButton(.transcript, label: "Transcript", accent: ResonancePalette.cyan)
                segmentButton(.study, label: "Study", accent: ResonancePalette.cyan, showDot: hasMoments)
            }
            .padding(3)
            .background(ResonancePalette.card)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )

            Button(action: onSaveMoment) {
                Image(systemName: "bookmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ResonancePalette.amber)
                    .frame(width: 36, height: 36)
                    .background(ResonancePalette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Save Timestamped Moment")
        }
    }

    private func segmentButton(
        _ target: NowPlayingView.StudyDrawer,
        label: String,
        accent: Color,
        showDot: Bool = false
    ) -> some View {
        let active = openDrawer == target
        let bg: Color = active ? accent : Color.clear
        let fg: Color = active ? .black : .white.opacity(0.84)
        return Button {
            onSelect(target)
        } label: {
            HStack(spacing: 4) {
                Text(label)
                    .font(.caption.weight(active ? .heavy : .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                if showDot && !active {
                    Circle()
                        .fill(ResonancePalette.amber)
                        .frame(width: 5, height: 5)
                }
            }
            .foregroundStyle(fg)
            .frame(maxWidth: .infinity, minHeight: 30)
            .padding(.horizontal, 6)
            .background(bg)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Native Word Graph Drawer (Audio-to-Atom Spoken Hotspots & Cross-Hub Molecular Bridges)

private struct EpisodeWordGraphDrawer: View {
    let episode: PodcastEpisode
    let graph: EpisodeMolecularGraph
    @ObservedObject var catalog: CatalogService
    let onSeekTimestamp: (Double) -> Void
    let onSwitchEpisode: (PodcastEpisode) -> Void
    let onOpenMolecularTarget: (MolecularViewerTarget) -> Void

    var body: some View {
        let hotspots = graph.parsedHotspots
        let bridges = graph.parsedBridges
        let pdbs = graph.verifiedPdbs
        let themes = graph.th ?? []

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Text("🕸️ SPOKEN MOLECULAR WORD GRAPH")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(ResonancePalette.cyan)
                Spacer()
                Text("\(hotspots.count) hotspots · \(bridges.count) bridges")
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            if !themes.isEmpty || !pdbs.isEmpty {
                FlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(themes, id: \.self) { theme in
                        Text(Self.themeLabel(theme))
                            .font(.system(size: 10, weight: .heavy))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Self.categoryColor(theme).opacity(0.16))
                            .foregroundStyle(Self.categoryColor(theme))
                            .clipShape(Capsule())
                    }
                    ForEach(pdbs.prefix(6), id: \.self) { pid in
                        Button {
                            onOpenMolecularTarget(MolecularViewerTarget(
                                kind: .pocketLab(pdbId: pid, title: episode.splitTitle.headline, pH: nil, viscosityCp: nil),
                                driveId: episode.driveId,
                                epNumber: episode.epNumber
                            ))
                        } label: {
                            Text("🧲 \(pid)")
                                .font(.system(size: 10, weight: .heavy).monospaced())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(ResonancePalette.amber.opacity(0.20))
                                .foregroundStyle(ResonancePalette.amber)
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(ResonancePalette.amber.opacity(0.5), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !hotspots.isEmpty {
                Text("🎙️ AUDIO-TO-ATOM SPOKEN HOTSPOTS (\(hotspots.count))")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(ResonancePalette.emerald)

                ForEach(hotspots) { hs in
                    WordGraphHotspotCard(
                        hotspot: hs,
                        episode: episode,
                        allPdbs: pdbs.isEmpty ? episode.pdbs.map(\.id) : pdbs,
                        onSeekTimestamp: onSeekTimestamp,
                        onOpenMolecularTarget: onOpenMolecularTarget
                    )
                }
            }

            if !bridges.isEmpty {
                Text("🌉 CROSS-HUB MOLECULAR BRIDGES (\(bridges.count))")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(ResonancePalette.purple)

                ForEach(bridges) { br in
                    WordGraphBridgeCard(
                        bridge: br,
                        resolvedEpisode: catalog.episode(forDriveId: br.otherDriveId) ?? catalog.episode(forNumber: br.otherEp),
                        onSwitchEpisode: onSwitchEpisode
                    )
                }
            }
        }
        .padding(14)
        .background(ResonancePalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(ResonancePalette.cyan.opacity(0.32), lineWidth: 1))
    }

    fileprivate static func categoryColor(_ cat: String) -> Color {
        switch cat.lowercased() {
        case "ph", "ph-protonation": return Color(hex: "#FB7185")
        case "viscosity", "viscosity-crowding": return ResonancePalette.amber
        case "residue": return ResonancePalette.emerald
        case "debate", "clinical-to-atomic": return ResonancePalette.purple
        default: return ResonancePalette.cyan
        }
    }

    fileprivate static func themeLabel(_ cat: String) -> String {
        switch cat.lowercased() {
        case "ph": return "🧪 Blood pH"
        case "viscosity": return "💧 Viscosity η"
        case "residue": return "🔬 Residue Contact"
        case "debate": return "⚔️ Debate"
        case "pocket": return "🧲 Binding Pocket"
        default: return cat.capitalized
        }
    }
}

private struct WordGraphHotspotCard: View {
    let hotspot: EpisodeMolecularGraph.SpokenHotspot
    let episode: PodcastEpisode
    let allPdbs: [String]
    let onSeekTimestamp: (Double) -> Void
    let onOpenMolecularTarget: (MolecularViewerTarget) -> Void

    var body: some View {
        let tint = EpisodeWordGraphDrawer.categoryColor(hotspot.category)
        VStack(alignment: .leading, spacing: 7) {
            FlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                Button {
                    onSeekTimestamp(hotspot.timeSec)
                } label: {
                    Label("Jump \(TimeFormatter.clock(hotspot.timeSec))", systemImage: "play.fill")
                        .font(.caption2.monospacedDigit().weight(.heavy))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(tint.opacity(0.22))
                        .foregroundStyle(tint)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(tint.opacity(0.5), lineWidth: 1))
                }
                .buttonStyle(.plain)

                Text(EpisodeWordGraphDrawer.themeLabel(hotspot.category))
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.07))
                    .foregroundStyle(.white.opacity(0.85))
                    .clipShape(Capsule())

                if hotspot.pdbId.count == 4 {
                    Button {
                        onOpenMolecularTarget(MolecularViewerTarget(
                            kind: .pdb(id: hotspot.pdbId, allPdbs: allPdbs.isEmpty ? [hotspot.pdbId] : allPdbs, title: episode.splitTitle.headline),
                            driveId: episode.driveId,
                            epNumber: episode.epNumber
                        ))
                    } label: {
                        Text("🧬 \(hotspot.pdbId)")
                            .font(.system(size: 10, weight: .heavy).monospaced())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(ResonancePalette.emerald.opacity(0.18))
                            .foregroundStyle(ResonancePalette.emerald)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        onOpenMolecularTarget(MolecularViewerTarget(
                            kind: .pocketLab(pdbId: hotspot.pdbId, title: episode.splitTitle.headline, pH: nil, viscosityCp: nil),
                            driveId: episode.driveId,
                            epNumber: episode.epNumber
                        ))
                    } label: {
                        Text("🧲 Feel Forces")
                            .font(.system(size: 10, weight: .heavy))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(ResonancePalette.amber.opacity(0.18))
                            .foregroundStyle(ResonancePalette.amber)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            if !hotspot.quote.isEmpty {
                Text("“\(hotspot.quote)”")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !hotspot.residues.isEmpty {
                FlowLayout(horizontalSpacing: 5, verticalSpacing: 5) {
                    ForEach(hotspot.residues.prefix(8), id: \.self) { res in
                        Text(res)
                            .font(.system(size: 10, weight: .bold).monospaced())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(ResonancePalette.cyan.opacity(0.14))
                            .foregroundStyle(ResonancePalette.cyan)
                            .clipShape(Capsule())
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ResonancePalette.background)
        .clipShape(RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(tint.opacity(0.24), lineWidth: 1))
    }
}

private struct WordGraphBridgeCard: View {
    let bridge: EpisodeMolecularGraph.MolecularBridge
    let resolvedEpisode: PodcastEpisode?
    let onSwitchEpisode: (PodcastEpisode) -> Void

    private var bridgeKindLabel: String {
        switch bridge.kind {
        case "ph-protonation": return "🧪 pH Protonation Bridge"
        case "viscosity-crowding": return "💧 Viscosity & Crowding Bridge"
        case "clinical-to-atomic": return "🩺 Clinical ↔ Atomic Bridge"
        default: return "🧬 Shared PDB Bridge"
        }
    }

    var body: some View {
        let tint = EpisodeWordGraphDrawer.categoryColor(bridge.kind)
        let displayTitle = resolvedEpisode?.splitTitle.headline ?? (bridge.title.isEmpty ? "Episode #\(bridge.otherEp)" : bridge.title)
        let hubDisplay = resolvedEpisode?.channelTitle ?? bridge.otherHub.replacingOccurrences(of: "-", with: " ").capitalized

        Button {
            if let ep = resolvedEpisode {
                onSwitchEpisode(ep)
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(bridge.isCrossHub ? "🌐 \(hubDisplay.uppercased())" : hubDisplay.uppercased())
                        .font(.system(size: 9.5, weight: .heavy))
                        .foregroundStyle(tint)
                        .lineLimit(1)
                    Spacer()
                    Text(bridgeKindLabel)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Text(displayTitle)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)

                HStack(spacing: 6) {
                    if !bridge.sharedPdbs.isEmpty {
                        Text(bridge.sharedPdbs.prefix(4).joined(separator: " · "))
                            .font(.system(size: 10, weight: .heavy).monospaced())
                            .foregroundStyle(ResonancePalette.emerald)
                    }
                    Spacer()
                    if resolvedEpisode != nil {
                        Label("Play Episode", systemImage: "play.circle.fill")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(ResonancePalette.cyan)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ResonancePalette.background)
            .clipShape(RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(tint.opacity(0.28), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(resolvedEpisode == nil)
        .opacity(resolvedEpisode == nil ? 0.6 : 1.0)
    }
}
