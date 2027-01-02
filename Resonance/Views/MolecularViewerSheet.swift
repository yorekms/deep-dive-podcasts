import AVFoundation
import AVKit
import Combine
import CoreHaptics
import SwiftUI
import UIKit
import WebKit

// MARK: - SwiftUI Environment Action for Launching the Live 1080p Video & 3D Molecular Stage

struct OpenMolecularViewerAction {
    let handler: (MolecularViewerTarget) -> Void
    func callAsFunction(_ target: MolecularViewerTarget) {
        handler(target)
    }
}

private struct OpenMolecularViewerKey: EnvironmentKey {
    static let defaultValue = OpenMolecularViewerAction { _ in }
}

extension EnvironmentValues {
    var openMolecularViewer: OpenMolecularViewerAction {
        get { self[OpenMolecularViewerKey.self] }
        set { self[OpenMolecularViewerKey.self] = newValue }
    }
}

// MARK: - Lightweight WebVTT Caption Parser (for Fullscreen-Compatible 1080p Science Captions)

private struct VTTCue: Hashable, Sendable {
    let start: Double
    let end: Double
    let text: String
}

private enum WebVTTParser {
    static func parse(_ raw: String) -> [VTTCue] {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let blocks = normalized.components(separatedBy: "\n\n")
        var cues: [VTTCue] = []
        for block in blocks {
            let lines = block
                .components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            guard let arrowIdx = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let timingLine = lines[arrowIdx]
            let parts = timingLine.components(separatedBy: "-->")
            guard parts.count >= 2 else { continue }
            let startStr = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let endToken = parts[1].trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: .whitespaces).first ?? ""
            guard let s = parseTimestamp(startStr), let e = parseTimestamp(endToken), e > s else { continue }
            let textLines = lines[(arrowIdx + 1)...]
            let joined = textLines.joined(separator: " ")
                .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                cues.append(VTTCue(start: s, end: e, text: joined))
            }
        }
        return cues.sorted { $0.start < $1.start }
    }

    private static func parseTimestamp(_ str: String) -> Double? {
        let cleaned = str.replacingOccurrences(of: ",", with: ".")
        let parts = cleaned.components(separatedBy: ":")
        if parts.count == 3,
           let h = Double(parts[0]),
           let m = Double(parts[1]),
           let s = Double(parts[2]) {
            return h * 3600 + m * 60 + s
        }
        if parts.count == 2,
           let m = Double(parts[0]),
           let s = Double(parts[1]) {
            return m * 60 + s
        }
        return nil
    }
}

// MARK: - Native Hardware 1080p AVPlayer Controller (Bypasses GitHub Releases application/octet-stream + Syncs Podcast Audio)

private final class VideoPlayerCleanupBag {
    let player: AVPlayer
    var timeObserver: Any?
    var statusObservation: NSKeyValueObservation?
    var muteObservation: NSKeyValueObservation?
    var endObserver: NSObjectProtocol?
    var podcastPlayingCancellable: AnyCancellable?
    var captionsTask: Task<Void, Never>?

    init(player: AVPlayer) {
        self.player = player
    }

    func releaseAll() {
        captionsTask?.cancel()
        captionsTask = nil
        statusObservation?.invalidate()
        statusObservation = nil
        muteObservation?.invalidate()
        muteObservation = nil
        if let obs = endObserver {
            NotificationCenter.default.removeObserver(obs)
            endObserver = nil
        }
        if let tObs = timeObserver {
            player.removeTimeObserver(tObs)
            timeObserver = nil
        }
        podcastPlayingCancellable?.cancel()
        podcastPlayingCancellable = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    deinit {
        releaseAll()
    }
}

@MainActor
private final class MolecularVideoController: ObservableObject {
    let avPlayer = AVPlayer()
    private let bag: VideoPlayerCleanupBag

    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var isVideoMuted: Bool = true
    @Published var isLoading: Bool = true
    @Published var errorMessage: String? = nil
    @Published var activeCaption: String? = nil

    @Published var captionsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(captionsEnabled, forKey: "resonance_cinema_cc_v1")
            updateActiveCaption(for: currentTime)
        }
    }

    @Published var actionCut: ActionCinemaFilm.Cut {
        didSet {
            UserDefaults.standard.set(actionCut.rawValue, forKey: "resonance_cinema_action_cut_v1")
        }
    }

    @Published var powersCut: PowersOfTenEpisode.Cut {
        didSet {
            UserDefaults.standard.set(powersCut.rawValue, forKey: "resonance_cinema_powers_cut_v1")
        }
    }

    private weak var podcastPlayer: AudioPlayerEngine?
    private var cues: [VTTCue] = []
    private var loadedMediaKey: String = ""
    private var pendingSeekTime: Double? = nil

    init() {
        self.bag = VideoPlayerCleanupBag(player: avPlayer)
        let d = UserDefaults.standard
        if d.object(forKey: "resonance_cinema_cc_v1") == nil {
            self.captionsEnabled = true
        } else {
            self.captionsEnabled = d.bool(forKey: "resonance_cinema_cc_v1")
        }
        if let rawAct = d.string(forKey: "resonance_cinema_action_cut_v1"),
           let parsed = ActionCinemaFilm.Cut(rawValue: rawAct) {
            self.actionCut = parsed
        } else {
            self.actionCut = .hudOpenAI
        }
        if let rawPot = d.string(forKey: "resonance_cinema_powers_cut_v1"),
           let parsed = PowersOfTenEpisode.Cut(rawValue: rawPot) {
            self.powersCut = parsed
        } else {
            self.powersCut = .hud
        }

        avPlayer.automaticallyWaitsToMinimizeStalling = true
        avPlayer.preventsDisplaySleepDuringVideoPlayback = true
        avPlayer.actionAtItemEnd = .none
    }

    func attach(podcastPlayer: AudioPlayerEngine) {
        self.podcastPlayer = podcastPlayer

        if bag.timeObserver == nil {
            let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
            bag.timeObserver = avPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
                let sec = CMTimeGetSeconds(time)
                guard sec.isFinite else { return }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.currentTime = max(0, sec)
                    if let itemDur = self.avPlayer.currentItem?.duration {
                        let dSec = CMTimeGetSeconds(itemDur)
                        if dSec.isFinite && dSec > 0 {
                            self.duration = dSec
                        }
                    }
                    self.updateActiveCaption(for: self.currentTime)
                }
            }
        }

        if bag.muteObservation == nil {
            bag.muteObservation = avPlayer.observe(\.isMuted, options: [.new]) { [weak self] player, _ in
                let mutedNow = player.isMuted
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if self.isVideoMuted != mutedNow {
                        self.isVideoMuted = mutedNow
                    }
                    // If the user unmuted from native fullscreen video HUD, pause the podcast cleanly!
                    if !mutedNow, let pod = self.podcastPlayer, pod.isPlaying {
                        pod.pause()
                    }
                }
            }
        }

        if bag.podcastPlayingCancellable == nil {
            bag.podcastPlayingCancellable = podcastPlayer.$isPlaying
                .receive(on: DispatchQueue.main)
                .sink { [weak self] podIsPlaying in
                    guard let self else { return }
                    // If the user resumes the podcast from the bottom bar while hearing film VO, auto-mute & loop the film!
                    if podIsPlaying && !self.avPlayer.isMuted {
                        self.avPlayer.isMuted = true
                        self.isVideoMuted = true
                    }
                }
        }
    }

    func loadActionFilm(_ film: ActionCinemaFilm, preserveTime: Double? = nil) {
        let chosenCut: ActionCinemaFilm.Cut = film.videos[actionCut.rawValue]?.isEmpty == false
            ? actionCut
            : (film.availableCuts.first ?? .hudOpenAI)
        if chosenCut != actionCut { actionCut = chosenCut }
        guard let url = film.videoURL(for: chosenCut) else {
            errorMessage = "Video stream unavailable for \(film.shortTitle)."
            isLoading = false
            return
        }
        let key = "action:\(film.id):\(chosenCut.rawValue)"
        loadStream(
            url: url,
            captionsURL: film.captionsURL,
            fallbackDuration: film.durationSec,
            mediaKey: key,
            preserveTime: preserveTime
        )
    }

    func loadPowersEpisode(_ pot: PowersOfTenEpisode, preserveTime: Double? = nil) {
        let chosenCut: PowersOfTenEpisode.Cut = pot.videos[powersCut.rawValue]?.isEmpty == false
            ? powersCut
            : (pot.availableCuts.first ?? .hud)
        if chosenCut != powersCut { powersCut = chosenCut }
        guard let url = pot.videoURL(for: chosenCut) else {
            errorMessage = "Video stream unavailable for \(pot.organ)."
            isLoading = false
            return
        }
        let key = "powers:\(pot.id):\(chosenCut.rawValue)"
        loadStream(
            url: url,
            captionsURL: pot.captionsURL,
            fallbackDuration: pot.durationSec,
            mediaKey: key,
            preserveTime: preserveTime
        )
    }

    func switchActionCut(_ cut: ActionCinemaFilm.Cut, for film: ActionCinemaFilm) {
        guard cut != actionCut else { return }
        let t = currentTime
        actionCut = cut
        loadActionFilm(film, preserveTime: t)
    }

    func switchPowersCut(_ cut: PowersOfTenEpisode.Cut, for pot: PowersOfTenEpisode) {
        guard cut != powersCut else { return }
        let t = currentTime
        powersCut = cut
        loadPowersEpisode(pot, preserveTime: t)
    }

    func toggleFilmAudio() {
        if avPlayer.isMuted {
            if let pod = podcastPlayer, pod.isPlaying {
                pod.pause()
            }
            avPlayer.isMuted = false
            isVideoMuted = false
            if avPlayer.timeControlStatus != .playing {
                avPlayer.play()
            }
        } else {
            avPlayer.isMuted = true
            isVideoMuted = true
            if let pod = podcastPlayer, pod.activeEpisode != nil, !pod.isPlaying {
                pod.play()
            }
        }
    }

    func seek(to seconds: Double) {
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        avPlayer.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = max(0, seconds)
        updateActiveCaption(for: currentTime)
        if avPlayer.timeControlStatus != .playing {
            avPlayer.play()
        }
    }

    func retryCurrent(actionFilm: ActionCinemaFilm?, powersEp: PowersOfTenEpisode?) {
        loadedMediaKey = ""
        if let film = actionFilm {
            loadActionFilm(film, preserveTime: currentTime > 1 ? currentTime : nil)
        } else if let pot = powersEp {
            loadPowersEpisode(pot, preserveTime: currentTime > 1 ? currentTime : nil)
        }
    }

    func stopAndRelease() {
        bag.releaseAll()
        loadedMediaKey = ""
        cues = []
        activeCaption = nil
    }

    private func loadStream(
        url: URL,
        captionsURL: URL?,
        fallbackDuration: Double,
        mediaKey: String,
        preserveTime: Double?
    ) {
        guard mediaKey != loadedMediaKey else { return }
        loadedMediaKey = mediaKey
        errorMessage = nil
        isLoading = true
        duration = fallbackDuration
        pendingSeekTime = (preserveTime ?? 0) > 0.3 ? preserveTime : nil

        // Match online player v2.8.0: muted & looping when podcast is rolling; unmuted doc VO if podcast is paused!
        if preserveTime == nil {
            let podcastRolling = podcastPlayer?.isPlaying == true
            avPlayer.isMuted = podcastRolling
            isVideoMuted = podcastRolling
        }

        // CRITICAL: GitHub Releases 302-redirects .mp4 assets to extensionless URLs with Content-Type: application/octet-stream.
        // Passing AVURLAssetOverrideMIMETypeKey guarantees instant hardware 1080p decoding on iOS AVPlayer!
        let asset = AVURLAsset(url: url, options: [AVURLAssetOverrideMIMETypeKey: "video/mp4"])
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 12

        bag.statusObservation?.invalidate()
        bag.statusObservation = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            let st = observedItem.status
            let errText = observedItem.error?.localizedDescription
            Task { @MainActor [weak self] in
                guard let self, self.avPlayer.currentItem === observedItem else { return }
                switch st {
                case .readyToPlay:
                    self.isLoading = false
                    self.errorMessage = nil
                    let dSec = CMTimeGetSeconds(observedItem.duration)
                    if dSec.isFinite && dSec > 0 { self.duration = dSec }
                    if let resumeSec = self.pendingSeekTime {
                        self.pendingSeekTime = nil
                        let cm = CMTime(seconds: resumeSec, preferredTimescale: 600)
                        self.avPlayer.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                            Task { @MainActor in self?.avPlayer.play() }
                        }
                    } else {
                        self.avPlayer.play()
                    }
                case .failed:
                    self.isLoading = false
                    self.errorMessage = errText ?? "Unable to load 1080p video stream."
                case .unknown:
                    self.isLoading = true
                @unknown default:
                    break
                }
            }
        }

        if let obs = bag.endObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        bag.endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.avPlayer.isMuted {
                    self.avPlayer.seek(to: .zero)
                    self.avPlayer.play()
                }
            }
        }

        avPlayer.replaceCurrentItem(with: item)
        avPlayer.play()

        // Fetch WebVTT captions asynchronously
        bag.captionsTask?.cancel()
        cues = []
        activeCaption = nil
        if let capURL = captionsURL {
            bag.captionsTask = Task { [weak self] in
                guard let (data, resp) = try? await URLSession.shared.data(from: capURL),
                      let http = resp as? HTTPURLResponse, http.statusCode == 200,
                      let str = String(data: data, encoding: .utf8) else { return }
                let parsed = WebVTTParser.parse(str)
                guard !Task.isCancelled else { return }
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.cues = parsed
                    self.updateActiveCaption(for: self.currentTime)
                }
            }
        }
    }

    private func updateActiveCaption(for sec: Double) {
        guard captionsEnabled, !cues.isEmpty else {
            if activeCaption != nil { activeCaption = nil }
            return
        }
        let match = cues.first(where: { sec >= $0.start && sec <= $0.end })?.text
        if activeCaption != match {
            activeCaption = match
        }
    }
}

// MARK: - Orientation Helper (Supports 1-Tap Widescreen Even With Portrait Lock On)

@MainActor
private enum ScreenOrientationHelper {
    static var currentBoundsSize: CGSize {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let active = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first {
            return active.keyWindow?.bounds.size ?? active.screen.bounds.size
        }
        return CGSize(width: 393, height: 852)
    }

    static func request(_ mask: UIInterfaceOrientationMask) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let windowScene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
            return
        }
        if #available(iOS 16.0, *) {
            let prefs = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: mask)
            windowScene.requestGeometryUpdate(prefs) { _ in }
        }
    }
}

// MARK: - Native AVPlayerViewController with Fullscreen-Preserved Science Captions

private struct NativeAVVideoView: UIViewControllerRepresentable {
    let avPlayer: AVPlayer
    let captionText: String?
    let isLandscape: Bool

    final class Coordinator {
        let captionPill = UIView()
        let captionLabel = UILabel()
        var bottomConstraint: NSLayoutConstraint?

        init() {
            captionPill.backgroundColor = UIColor.black.withAlphaComponent(0.76)
            captionPill.layer.cornerRadius = 8
            captionPill.layer.masksToBounds = true
            captionPill.isUserInteractionEnabled = false
            captionPill.translatesAutoresizingMaskIntoConstraints = false
            captionPill.isHidden = true

            captionLabel.textColor = .white
            captionLabel.font = UIFont.systemFont(ofSize: 13.5, weight: .semibold)
            captionLabel.numberOfLines = 3
            captionLabel.textAlignment = .center
            captionLabel.translatesAutoresizingMaskIntoConstraints = false

            captionPill.addSubview(captionLabel)
            NSLayoutConstraint.activate([
                captionLabel.topAnchor.constraint(equalTo: captionPill.topAnchor, constant: 5),
                captionLabel.bottomAnchor.constraint(equalTo: captionPill.bottomAnchor, constant: -5),
                captionLabel.leadingAnchor.constraint(equalTo: captionPill.leadingAnchor, constant: 10),
                captionLabel.trailingAnchor.constraint(equalTo: captionPill.trailingAnchor, constant: -10)
            ])
        }

        func install(in overlay: UIView) {
            guard captionPill.superview == nil else { return }
            overlay.addSubview(captionPill)
            let bottom = captionPill.bottomAnchor.constraint(equalTo: overlay.safeAreaLayoutGuide.bottomAnchor, constant: -40)
            bottomConstraint = bottom
            NSLayoutConstraint.activate([
                captionPill.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
                captionPill.leadingAnchor.constraint(greaterThanOrEqualTo: overlay.safeAreaLayoutGuide.leadingAnchor, constant: 14),
                captionPill.trailingAnchor.constraint(lessThanOrEqualTo: overlay.safeAreaLayoutGuide.trailingAnchor, constant: -14),
                bottom
            ])
        }

        func updateStyle(isLandscape: Bool) {
            captionLabel.font = UIFont.systemFont(ofSize: isLandscape ? 14.5 : 13.0, weight: .semibold)
            bottomConstraint?.constant = isLandscape ? -34 : -40
        }

        func updateCaption(_ text: String?) {
            if let text, !text.isEmpty {
                captionLabel.text = text
                captionPill.isHidden = false
            } else {
                captionPill.isHidden = true
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = avPlayer
        vc.showsPlaybackControls = true
        vc.videoGravity = .resizeAspect
        // CRITICAL: Never hijack Lock Screen / CarPlay podcast Now Playing controls!
        vc.updatesNowPlayingInfoCenter = false
        vc.allowsPictureInPicturePlayback = false
        vc.entersFullScreenWhenPlaybackBegins = false
        vc.exitsFullScreenWhenPlaybackEnds = false
        vc.view.backgroundColor = isLandscape ? .black : UIColor(red: 0.024, green: 0.039, blue: 0.078, alpha: 1.0)
        if let overlay = vc.contentOverlayView {
            context.coordinator.install(in: overlay)
        }
        context.coordinator.updateStyle(isLandscape: isLandscape)
        context.coordinator.updateCaption(captionText)
        return vc
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        if uiViewController.player !== avPlayer {
            uiViewController.player = avPlayer
        }
        uiViewController.view.backgroundColor = isLandscape ? .black : UIColor(red: 0.024, green: 0.039, blue: 0.078, alpha: 1.0)
        if let overlay = uiViewController.contentOverlayView {
            context.coordinator.install(in: overlay)
        }
        context.coordinator.updateStyle(isLandscape: isLandscape)
        context.coordinator.updateCaption(captionText)
    }
}

// MARK: - Shared 1080p Video Companion Details (Portrait Below Video + Landscape Slide-Over Drawer)

private enum NativeVideoMediaItem: Equatable {
    case action(ActionCinemaFilm)
    case powers(PowersOfTenEpisode)
}

private struct NativeVideoCompanionDetails: View {
    let item: NativeVideoMediaItem
    @ObservedObject var videoCtrl: MolecularVideoController
    @ObservedObject var catalog: CatalogService
    @ObservedObject var player: AudioPlayerEngine
    let isCompactDrawer: Bool
    let onRequestLandscape: (() -> Void)?
    let onSwitchTarget: (MolecularViewerTarget) -> Void
    let onSeekPodcast: (Double) -> Void

    @State private var showExpertNote: Bool = false

    private var actionFilm: ActionCinemaFilm? {
        if case .action(let f) = item { return f }
        return nil
    }

    private var powersEp: PowersOfTenEpisode? {
        if case .powers(let p) = item { return p }
        return nil
    }

    private var currentStreamURL: URL? {
        if let film = actionFilm { return film.videoURL(for: videoCtrl.actionCut) }
        if let pot = powersEp { return pot.videoURL(for: videoCtrl.powersCut) }
        return nil
    }

    private var activeActionShot: ActionFilmShot? {
        guard let shots = actionFilm?.shots, !shots.isEmpty else { return nil }
        let t = videoCtrl.currentTime
        return shots.last(where: { t >= $0.startSec }) ?? shots.first
    }

    private var activePowersShot: PowersOfTenShot? {
        guard let shots = powersEp?.shots, !shots.isEmpty else { return nil }
        let t = videoCtrl.currentTime
        return shots.last(where: { t >= $0.t }) ?? shots.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Audio Coordination, Captions & Fullscreen Action Strip
            FlowLayout(horizontalSpacing: 7, verticalSpacing: 7) {
                Button {
                    Haptics.medium()
                    videoCtrl.toggleFilmAudio()
                } label: {
                    Label(
                        videoCtrl.isVideoMuted ? "Hear Film Audio (Pauses Podcast)" : "Mute Film (Resume Podcast)",
                        systemImage: videoCtrl.isVideoMuted ? "speaker.wave.2.fill" : "speaker.slash.fill"
                    )
                    .font(.caption2.weight(.heavy))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(videoCtrl.isVideoMuted ? Color(hex: "#F43F5E").opacity(0.22) : ResonancePalette.emerald.opacity(0.22))
                    .foregroundStyle(videoCtrl.isVideoMuted ? Color(hex: "#FB7185") : ResonancePalette.emerald)
                    .clipShape(Capsule())
                    .overlay(
                        Capsule().stroke(
                            videoCtrl.isVideoMuted ? Color(hex: "#F43F5E").opacity(0.55) : ResonancePalette.emerald.opacity(0.55),
                            lineWidth: 1
                        )
                    )
                }
                .buttonStyle(.plain)

                if let onRequestLandscape, !isCompactDrawer {
                    Button {
                        Haptics.medium()
                        onRequestLandscape()
                    } label: {
                        Label("Widescreen", systemImage: "arrow.up.left.and.arrow.down.right")
                            .font(.caption2.weight(.heavy))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(ResonancePalette.cyan.opacity(0.22))
                            .foregroundStyle(ResonancePalette.cyan)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(ResonancePalette.cyan.opacity(0.55), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    Haptics.selection()
                    videoCtrl.captionsEnabled.toggle()
                } label: {
                    Label("CC", systemImage: videoCtrl.captionsEnabled ? "captions.bubble.fill" : "captions.bubble")
                        .font(.caption2.weight(.heavy))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(videoCtrl.captionsEnabled ? ResonancePalette.cyan.opacity(0.22) : Color.white.opacity(0.07))
                        .foregroundStyle(videoCtrl.captionsEnabled ? ResonancePalette.cyan : .secondary)
                        .clipShape(Capsule())
                        .overlay(
                            Capsule().stroke(
                                videoCtrl.captionsEnabled ? ResonancePalette.cyan.opacity(0.5) : Color.white.opacity(0.14),
                                lineWidth: 1
                            )
                        )
                }
                .buttonStyle(.plain)

                if let film = actionFilm,
                   let peakSec = film.podcast?.peakSec, peakSec > 0,
                   let filmEp = film.podcast?.ep,
                   player.activeEpisode?.epNumber == filmEp {
                    Button {
                        Haptics.medium()
                        if !videoCtrl.isVideoMuted { videoCtrl.toggleFilmAudio() }
                        onSeekPodcast(peakSec)
                    } label: {
                        Label("Podcast Peak \(film.podcast?.peakMmss ?? TimeFormatter.clock(peakSec))", systemImage: "waveform")
                            .font(.caption2.weight(.heavy))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(ResonancePalette.amber.opacity(0.20))
                            .foregroundStyle(ResonancePalette.amber)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(ResonancePalette.amber.opacity(0.5), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                if let streamURL = currentStreamURL {
                    ShareLink(item: streamURL) {
                        Label("Share 1080p", systemImage: "square.and.arrow.up")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.07))
                            .foregroundStyle(.white.opacity(0.85))
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }

            // Cut Switcher Row (Preserves exact video timestamp!)
            if let film = actionFilm, film.availableCuts.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(film.availableCuts) { cut in
                            let active = videoCtrl.actionCut == cut
                            Button {
                                Haptics.selection()
                                videoCtrl.switchActionCut(cut, for: film)
                            } label: {
                                Text(cut.shortLabel)
                                    .font(.caption2.weight(.heavy))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(active ? ResonancePalette.cyan : ResonancePalette.card)
                                    .foregroundStyle(active ? .black : .white.opacity(0.85))
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(active ? ResonancePalette.cyan : Color.white.opacity(0.14), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } else if let pot = powersEp, pot.availableCuts.count > 1 {
                HStack(spacing: 6) {
                    ForEach(pot.availableCuts) { cut in
                        let active = videoCtrl.powersCut == cut
                        Button {
                            Haptics.selection()
                            videoCtrl.switchPowersCut(cut, for: pot)
                        } label: {
                            Text(cut.shortLabel)
                                .font(.caption2.weight(.heavy))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(active ? ResonancePalette.purple : ResonancePalette.card)
                                .foregroundStyle(active ? .black : .white.opacity(0.85))
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(active ? ResonancePalette.purple : Color.white.opacity(0.14), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Film Header Metadata + Cross-Jumps into Interactive 3D WebGL
            if let film = actionFilm {
                actionFilmDetailBlock(film)
            } else if let pot = powersEp {
                powersOfTenDetailBlock(pot)
            }
        }
    }

    @ViewBuilder
    private func actionFilmDetailBlock(_ film: ActionCinemaFilm) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("SEASON \(film.season) · #\(film.seasonNum > 0 ? film.seasonNum : 1)")
                    .font(.system(size: 10, weight: .heavy))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color(hex: "#F43F5E").opacity(0.22))
                    .foregroundStyle(Color(hex: "#FB7185"))
                    .clipShape(Capsule())
                if !film.archetype.isEmpty {
                    Text(film.archetype)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(ResonancePalette.cyan)
                        .lineLimit(1)
                }
                Spacer()
                Text("\(Int(film.durationSec.rounded()))s · 1080p")
                    .font(.caption2.monospacedDigit().weight(.bold))
                    .foregroundStyle(.secondary)
            }

            Text(film.title)
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(.white)

            if !film.subtitle.isEmpty {
                Text(film.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Live Synced Act/Shot Note Card
            if let shot = activeActionShot {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(shot.act)
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(ResonancePalette.amber)
                        Spacer()
                        if !shot.scale.isEmpty {
                            Text(shot.scale)
                                .font(.system(size: 10, weight: .bold).monospacedDigit())
                                .foregroundStyle(ResonancePalette.cyan)
                        }
                    }
                    if !shot.badge.isEmpty {
                        Text(shot.badge)
                            .font(.system(size: 10, weight: .heavy).monospaced())
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    Text(showExpertNote && !shot.expertNote.isEmpty ? shot.expertNote : shot.curiousNote)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.92))
                        .fixedSize(horizontal: false, vertical: true)

                    if !shot.expertNote.isEmpty {
                        Button {
                            Haptics.selection()
                            showExpertNote.toggle()
                        } label: {
                            Text(showExpertNote ? "Show General Note" : "Show Structural Biologist Note")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(ResonancePalette.cyan)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ResonancePalette.card)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(ResonancePalette.amber.opacity(0.32), lineWidth: 1))
            }

            // 1-Tap Shot Chapter Scrubber Pills
            if !film.shots.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(film.shots) { shot in
                            let isCur = activeActionShot?.shotNum == shot.shotNum
                            Button {
                                Haptics.light()
                                videoCtrl.seek(to: shot.startSec)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(TimeFormatter.clock(shot.startSec)) · Shot \(shot.shotNum)")
                                        .font(.system(size: 10, weight: .heavy).monospacedDigit())
                                        .foregroundStyle(isCur ? .black : ResonancePalette.amber)
                                    Text(shot.act.replacingOccurrences(of: #"^ACT\s+[IVX]+\s*·\s*"#, with: "", options: .regularExpression))
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(isCur ? .black : .white)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(isCur ? ResonancePalette.amber : ResonancePalette.card)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(isCur ? ResonancePalette.amber : Color.white.opacity(0.12), lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // 1-Tap Switch to Interactive 3D Rig / 3D Hero / PDB Structures
            let linkedRig = film.mechId.flatMap { catalog.mechanismRig(forId: $0) }
            let linkedHero = film.cinemaSlug.flatMap { slug in catalog.cinemaHeroes.first(where: { $0.slug == slug }) }
            if linkedRig != nil || linkedHero != nil || !film.pdbs.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("SPIN THIS MOLECULE LIVE IN 3D")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(ResonancePalette.emerald)
                    FlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                        if let rig = linkedRig {
                            Button {
                                Haptics.medium()
                                onSwitchTarget(MolecularViewerTarget(kind: .mechanism(rig), driveId: player.activeEpisode?.driveId, epNumber: film.podcast?.ep ?? player.activeEpisode?.epNumber))
                            } label: {
                                Text("🧪 Spin 36f 3D Rig")
                                    .font(.caption2.weight(.heavy))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(ResonancePalette.amber.opacity(0.20))
                                    .foregroundStyle(ResonancePalette.amber)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(ResonancePalette.amber.opacity(0.5), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                        if let hero = linkedHero {
                            Button {
                                Haptics.medium()
                                onSwitchTarget(MolecularViewerTarget(
                                    kind: .hero(slug: hero.slug, label: hero.shortLabel, isShowcase: hero.isShowcase),
                                    driveId: player.activeEpisode?.driveId ?? hero.driveId,
                                    epNumber: player.activeEpisode?.epNumber ?? hero.ep
                                ))
                            } label: {
                                Text(hero.isShowcase ? "🧱 Open 80 nm 3D Stage" : "⚛️ Open 3D Hero")
                                    .font(.caption2.weight(.heavy))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(ResonancePalette.cyan.opacity(0.20))
                                    .foregroundStyle(ResonancePalette.cyan)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(ResonancePalette.cyan.opacity(0.5), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                        ForEach(film.pdbs, id: \.self) { pid in
                            let hasMem = catalog.hasBilayer(pdbId: pid)
                            Button {
                                Haptics.light()
                                onSwitchTarget(MolecularViewerTarget(
                                    kind: .pdb(id: pid, allPdbs: film.pdbs, title: film.shortTitle),
                                    driveId: player.activeEpisode?.driveId,
                                    epNumber: film.podcast?.ep ?? player.activeEpisode?.epNumber
                                ))
                            } label: {
                                Text("\(hasMem ? "🧱" : "🧬") PDB \(pid)")
                                    .font(.caption2.monospaced().weight(.heavy))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(ResonancePalette.emerald.opacity(0.18))
                                    .foregroundStyle(ResonancePalette.emerald)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(ResonancePalette.emerald.opacity(0.45), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                        if let firstPdb = film.pdbs.first {
                            Button {
                                Haptics.medium()
                                onSwitchTarget(MolecularViewerTarget(
                                    kind: .pocketLab(pdbId: firstPdb, title: film.shortTitle, pH: nil, viscosityCp: nil),
                                    driveId: player.activeEpisode?.driveId,
                                    epNumber: film.podcast?.ep ?? player.activeEpisode?.epNumber
                                ))
                            } label: {
                                Text("🧲 Feel Forces (pH & η)")
                                    .font(.caption2.weight(.heavy))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(ResonancePalette.amber.opacity(0.22))
                                    .foregroundStyle(ResonancePalette.amber)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(ResonancePalette.amber.opacity(0.55), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // Color-Coded Molecular Legend
            if !film.legend.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("COLOR LEGEND")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(.secondary)
                    FlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                        ForEach(film.legend) { entry in
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(Color(hex: entry.hex))
                                    .frame(width: 8, height: 8)
                                Text(entry.label)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.88))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(ResonancePalette.card)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 1))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func powersOfTenDetailBlock(_ pot: PowersOfTenEpisode) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("POWERS OF TEN · #\(pot.num)")
                    .font(.system(size: 10, weight: .heavy))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(ResonancePalette.purple.opacity(0.24))
                    .foregroundStyle(ResonancePalette.purple)
                    .clipShape(Capsule())
                Text(pot.span)
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(ResonancePalette.cyan)
                Spacer()
                Text("\(Int(pot.durationSec.rounded()))s · 1080p")
                    .font(.caption2.monospacedDigit().weight(.bold))
                    .foregroundStyle(.secondary)
            }

            Text("\(pot.icon) \(pot.organ) — \(pot.title)")
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(.white)

            if !pot.subtitle.isEmpty {
                Text(pot.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !pot.shots.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("LOGARITHMIC SCALE RUNGS (TAP TO JUMP)")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(ResonancePalette.purple)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(pot.shots) { shot in
                                let isCur = activePowersShot?.id == shot.id
                                Button {
                                    Haptics.light()
                                    videoCtrl.seek(to: shot.t)
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(TimeFormatter.clock(shot.t)) · \(shot.rung)")
                                            .font(.system(size: 10, weight: .heavy).monospacedDigit())
                                            .foregroundStyle(isCur ? .black : ResonancePalette.purple)
                                        Text(shot.title)
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(isCur ? .black : .white)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 6)
                                    .background(isCur ? ResonancePalette.purple : ResonancePalette.card)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(isCur ? ResonancePalette.purple : Color.white.opacity(0.12), lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            let pdbs = pot.extractedPdbs
            if !pdbs.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("SPIN EXPERIMENTAL STRUCTURES IN 3D")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(ResonancePalette.emerald)
                    FlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                        ForEach(pdbs, id: \.self) { pid in
                            let hasMem = catalog.hasBilayer(pdbId: pid)
                            Button {
                                Haptics.light()
                                onSwitchTarget(MolecularViewerTarget(
                                    kind: .pdb(id: pid, allPdbs: pdbs, title: "\(pot.organ): \(pot.title)"),
                                    driveId: player.activeEpisode?.driveId,
                                    epNumber: player.activeEpisode?.epNumber
                                ))
                            } label: {
                                Text("\(hasMem ? "🧱" : "🧬") PDB \(pid)")
                                    .font(.caption2.monospaced().weight(.heavy))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(ResonancePalette.emerald.opacity(0.18))
                                    .foregroundStyle(ResonancePalette.emerald)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(ResonancePalette.emerald.opacity(0.45), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                        if let firstPdb = pdbs.first {
                            Button {
                                Haptics.medium()
                                onSwitchTarget(MolecularViewerTarget(
                                    kind: .pocketLab(pdbId: firstPdb, title: "\(pot.organ): \(pot.title)", pH: nil, viscosityCp: nil),
                                    driveId: player.activeEpisode?.driveId,
                                    epNumber: player.activeEpisode?.epNumber
                                ))
                            } label: {
                                Text("🧲 Feel Forces (pH & η)")
                                    .font(.caption2.weight(.heavy))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(ResonancePalette.amber.opacity(0.22))
                                    .foregroundStyle(ResonancePalette.amber)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(ResonancePalette.amber.opacity(0.55), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Native 1080p Molecular Video Stage (Action Cinema 100 + Powers of Ten 87)

private struct NativeMolecularVideoStage: View {
    let item: NativeVideoMediaItem
    @ObservedObject var videoCtrl: MolecularVideoController
    @ObservedObject var catalog: CatalogService
    @ObservedObject var player: AudioPlayerEngine
    let isLandscape: Bool
    let containerWidth: CGFloat
    let onRequestLandscape: () -> Void
    let onSwitchTarget: (MolecularViewerTarget) -> Void
    let onSeekPodcast: (Double) -> Void

    private var actionFilm: ActionCinemaFilm? {
        if case .action(let f) = item { return f }
        return nil
    }

    private var powersEp: PowersOfTenEpisode? {
        if case .powers(let p) = item { return p }
        return nil
    }

    private var currentPosterURL: URL? {
        actionFilm?.posterURL ?? powersEp?.posterURL
    }

    private var portraitVideoHeight: CGFloat {
        max(200, containerWidth * 9.0 / 16.0)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Stable-identity Native 1080p Viewport: exact 16:9 in Portrait -> 100% edge-to-edge full widescreen in Landscape!
            ZStack {
                (isLandscape ? Color.black : Color(red: 0.02, green: 0.03, blue: 0.07))

                if let poster = currentPosterURL, videoCtrl.isLoading {
                    AsyncImage(url: poster) { phase in
                        if case .success(let img) = phase {
                            img.resizable().scaledToFit().opacity(0.45)
                        }
                    }
                }

                NativeAVVideoView(
                    avPlayer: videoCtrl.avPlayer,
                    captionText: videoCtrl.activeCaption,
                    isLandscape: isLandscape
                )

                if videoCtrl.isLoading {
                    VStack(spacing: 8) {
                        ProgressView().tint(ResonancePalette.cyan)
                        Text("Streaming 1080p Molecular IMAX…")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .allowsHitTesting(false)
                }

                if let err = videoCtrl.errorMessage {
                    VStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(ResonancePalette.amber)
                        Text(err)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                        Button("Retry 1080p Stream") {
                            Haptics.light()
                            videoCtrl.retryCurrent(actionFilm: actionFilm, powersEp: powersEp)
                        }
                        .font(.caption.weight(.heavy))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(ResonancePalette.cyan)
                        .foregroundStyle(.black)
                        .clipShape(Capsule())
                    }
                    .padding(14)
                    .background(.ultraThinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(16)
                }
            }
            .frame(
                maxWidth: .infinity,
                minHeight: isLandscape ? 0 : portraitVideoHeight,
                idealHeight: isLandscape ? nil : portraitVideoHeight,
                maxHeight: isLandscape ? .infinity : portraitVideoHeight
            )
            .background(Color.black)

            // Companion details sit cleanly below the video in Portrait (and move into the slide-over Info drawer in Landscape)
            if !isLandscape {
                ScrollView {
                    NativeVideoCompanionDetails(
                        item: item,
                        videoCtrl: videoCtrl,
                        catalog: catalog,
                        player: player,
                        isCompactDrawer: false,
                        onRequestLandscape: onRequestLandscape,
                        onSwitchTarget: onSwitchTarget,
                        onSeekPodcast: onSeekPodcast
                    )
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
            }
        }
        .background(isLandscape ? Color.black : Color(red: 0.024, green: 0.039, blue: 0.078))
        .onAppear {
            videoCtrl.attach(podcastPlayer: player)
            loadCurrentItem()
        }
        .onChange(of: item) { _, _ in
            loadCurrentItem()
        }
    }

    private func loadCurrentItem() {
        switch item {
        case .action(let film):
            videoCtrl.loadActionFilm(film)
        case .powers(let pot):
            videoCtrl.loadPowersEpisode(pot)
        }
    }
}

// MARK: - Native Searchable 1080p Cinema Catalog (All 100 Action Films + All 87 Powers-of-Ten Zooms)

private struct MolecularVideoCatalogView: View {
    let initialTab: VideoCatalogTab
    let isLandscape: Bool
    @ObservedObject var catalog: CatalogService
    let onSelectActionFilm: (ActionCinemaFilm) -> Void
    let onSelectPowersEpisode: (PowersOfTenEpisode) -> Void

    @State private var activeTab: VideoCatalogTab
    @State private var selectedSeason: Int = 0 // 0 = All Seasons
    @State private var query: String = ""

    init(
        initialTab: VideoCatalogTab,
        isLandscape: Bool,
        catalog: CatalogService,
        onSelectActionFilm: @escaping (ActionCinemaFilm) -> Void,
        onSelectPowersEpisode: @escaping (PowersOfTenEpisode) -> Void
    ) {
        self.initialTab = initialTab
        self.isLandscape = isLandscape
        self.catalog = catalog
        self.onSelectActionFilm = onSelectActionFilm
        self.onSelectPowersEpisode = onSelectPowersEpisode
        _activeTab = State(initialValue: initialTab)
    }

    private var availableSeasons: [Int] {
        Array(Set(catalog.actionFilms.map(\.season))).sorted()
    }

    private var filteredActionFilms: [ActionCinemaFilm] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return catalog.actionFilms.filter { f in
            if selectedSeason > 0 && f.season != selectedSeason { return false }
            guard !q.isEmpty else { return true }
            if f.title.lowercased().contains(q)
                || f.shortTitle.lowercased().contains(q)
                || f.subtitle.lowercased().contains(q)
                || f.archetype.lowercased().contains(q)
                || f.pdbs.contains(where: { $0.lowercased().contains(q) }) {
                return true
            }
            if let epNum = f.podcast?.ep, "\(epNum)".contains(q) { return true }
            return false
        }
    }

    private var filteredPowersEpisodes: [PowersOfTenEpisode] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return catalog.powersOfTenEpisodes.filter { pot in
            guard !q.isEmpty else { return true }
            return pot.organ.lowercased().contains(q)
                || pot.title.lowercased().contains(q)
                || pot.subtitle.lowercased().contains(q)
                || pot.dataSources.contains(where: { $0.lowercased().contains(q) })
                || pot.extractedPdbs.contains(where: { $0.lowercased().contains(q) })
        }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 10), count: isLandscape ? 3 : 2)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Cinema Library", selection: $activeTab) {
                    Text("🎬 Action Films (\(catalog.actionFilms.count))").tag(VideoCatalogTab.action)
                    Text("🔭 Powers of Ten (\(catalog.powersOfTenEpisodes.count))").tag(VideoCatalogTab.powers)
                }
                .pickerStyle(.segmented)

                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField(
                        activeTab == .action ? "Search 100 films, PDBs, mechanisms..." : "Search 87 organs, cryo-ET, PDBs...",
                        text: $query
                    )
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(ResonancePalette.card)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 1))

                if activeTab == .action && !availableSeasons.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            seasonChip(0, "All \(catalog.actionFilms.count)")
                            ForEach(availableSeasons, id: \.self) { s in
                                seasonChip(s, "S\(s)")
                            }
                        }
                    }
                }

                if activeTab == .action {
                    if catalog.actionFilms.isEmpty {
                        loadingEmptyCard("Syncing 100 1080p Action Cinema Films…")
                    } else {
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(filteredActionFilms) { film in
                                actionPosterCard(film)
                            }
                        }
                    }
                } else {
                    if catalog.powersOfTenEpisodes.isEmpty {
                        loadingEmptyCard("Syncing 87 Powers-of-Ten Multiscale Zooms…")
                    } else {
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(filteredPowersEpisodes) { pot in
                                powersPosterCard(pot)
                            }
                        }
                    }
                }
            }
            .padding(12)
        }
        .background(Color(red: 0.024, green: 0.039, blue: 0.078))
        .onChange(of: initialTab) { _, newVal in
            activeTab = newVal
        }
        .task {
            await catalog.ensureCinemaCatalogLoaded()
        }
    }

    private func seasonChip(_ season: Int, _ label: String) -> some View {
        let active = selectedSeason == season
        return Button {
            Haptics.selection()
            selectedSeason = season
        } label: {
            Text(label)
                .font(.caption2.weight(.heavy))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(active ? Color(hex: "#F43F5E") : ResonancePalette.card)
                .foregroundStyle(active ? .white : .secondary)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(active ? Color(hex: "#F43F5E") : Color.white.opacity(0.12), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func actionPosterCard(_ film: ActionCinemaFilm) -> some View {
        Button {
            Haptics.medium()
            onSelectActionFilm(film)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .bottomLeading) {
                    Rectangle()
                        .fill(Color.black)
                        .aspectRatio(16.0 / 9.0, contentMode: .fit)
                        .overlay {
                            if let u = film.posterURL {
                                AsyncImage(url: u) { phase in
                                    if case .success(let img) = phase {
                                        img.resizable().scaledToFill()
                                    } else {
                                        Color(hex: "#0F172A")
                                    }
                                }
                            }
                        }
                        .clipped()

                    HStack(spacing: 4) {
                        Text("S\(film.season)")
                            .font(.system(size: 9, weight: .black))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color(hex: "#F43F5E").opacity(0.92))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                        Spacer()
                        Image(systemName: "play.fill")
                            .font(.system(size: 10, weight: .black))
                            .foregroundStyle(.white)
                            .padding(5)
                            .background(Color.black.opacity(0.72))
                            .clipShape(Circle())
                    }
                    .padding(5)
                }
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                Text("\(film.icon) \(film.shortTitle)")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if !film.pdbs.isEmpty {
                    Text(film.pdbs.prefix(3).joined(separator: " · "))
                        .font(.system(size: 9.5, weight: .bold).monospaced())
                        .foregroundStyle(ResonancePalette.cyan)
                        .lineLimit(1)
                }
            }
            .padding(7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ResonancePalette.card)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.09), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func powersPosterCard(_ pot: PowersOfTenEpisode) -> some View {
        Button {
            Haptics.medium()
            onSelectPowersEpisode(pot)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .bottomLeading) {
                    Rectangle()
                        .fill(Color.black)
                        .aspectRatio(16.0 / 9.0, contentMode: .fit)
                        .overlay {
                            if let u = pot.posterURL {
                                AsyncImage(url: u) { phase in
                                    if case .success(let img) = phase {
                                        img.resizable().scaledToFill()
                                    } else {
                                        Color(hex: "#0F172A")
                                    }
                                }
                            }
                        }
                        .clipped()

                    HStack(spacing: 4) {
                        Text(pot.span)
                            .font(.system(size: 8.5, weight: .black))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(ResonancePalette.purple.opacity(0.92))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: "play.fill")
                            .font(.system(size: 10, weight: .black))
                            .foregroundStyle(.white)
                            .padding(5)
                            .background(Color.black.opacity(0.72))
                            .clipShape(Circle())
                    }
                    .padding(5)
                }
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                Text("\(pot.icon) \(pot.organ)")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(ResonancePalette.purple)
                    .lineLimit(1)

                Text(pot.title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ResonancePalette.card)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.09), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func loadingEmptyCard(_ msg: String) -> some View {
        VStack(spacing: 10) {
            ProgressView().tint(ResonancePalette.cyan)
            Text(msg)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(32)
    }
}

// MARK: - Weak WKScriptMessageHandler Proxy (Avoids WKUserContentController Retain Cycles)

@MainActor
private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?

    init(_ delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

// MARK: - Native CoreHaptics Biophysical Force Engine for Pocket Lab

@MainActor
private final class PocketHapticForceEngine {
    static let shared = PocketHapticForceEngine()

    private var engine: CHHapticEngine?
    private var engineRunning: Bool = false
    private var continuousPlayer: CHHapticAdvancedPatternPlayer?
    private var continuousStartDate: Date = .distantPast
    private var isStreamingActive: Bool = false
    private var watchdogTask: Task<Void, Never>?

    // Per-grab biophysical event tracking (prevents metronome chatter & detects barrier release)
    private var peakPullDuringGrab: Double = 0
    private var barrierReleaseFired: Bool = false
    private var lastClashPulseDate: Date = .distantPast
    private var lastBondPulseDate: Date = .distantPast
    private var lastAlbuminPulseDate: Date = .distantPast
    private var lastFallbackPulseDate: Date = .distantPast

    // Graceful fallback for devices without CoreHaptics hardware
    private let fallbackLight = UIImpactFeedbackGenerator(style: .light)
    private let fallbackMedium = UIImpactFeedbackGenerator(style: .medium)
    private let fallbackRigid = UIImpactFeedbackGenerator(style: .rigid)

    private var supportsCoreHaptics: Bool {
        CHHapticEngine.capabilitiesForHardware().supportsHaptics
    }

    private init() {
        NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.stop()
            }
        }
    }

    func handleForceStream(_ body: [String: Any]) {
        guard (body["type"] as? String) == "CRPPocketForceStream" else { return }
        let active = (body["active"] as? Bool) ?? ((body["active"] as? NSNumber)?.boolValue ?? false)
        guard active else {
            stop()
            return
        }

        let pullPn = max(0, (body["pullPn"] as? NSNumber)?.doubleValue ?? 0)
        let dragPn = max(0, (body["dragPn"] as? NSNumber)?.doubleValue ?? 0)
        let elecPn = max(0, (body["elecPn"] as? NSNumber)?.doubleValue ?? 0)
        let albPn = max(0, (body["albPn"] as? NSNumber)?.doubleValue ?? 0)
        let viscosityCp = max(0.5, (body["viscosityCp"] as? NSNumber)?.doubleValue ?? 3.8)
        let dispA = max(0, (body["dispA"] as? NSNumber)?.doubleValue ?? 0)
        let clashExcess = max(0, (body["clashExcess"] as? NSNumber)?.doubleValue ?? 0)
        let bondEvent = (body["bondEvent"] as? NSNumber)?.intValue ?? 0
        let albuminSnag = (body["albuminSnag"] as? Bool) ?? ((body["albuminSnag"] as? NSNumber)?.boolValue ?? false)

        if !isStreamingActive {
            isStreamingActive = true
            peakPullDuringGrab = 0
            barrierReleaseFired = false
        }
        scheduleWatchdog()

        // Compute physically grounded intensity (0..1) and sharpness (0..1):
        // - Quiet when resting in hand (< 4 pN)
        // - Smooth perceptual ramp across the 15..220 pN pocket unbinding curve
        // - Sharp taut string feel for electrostatic/pocket pull; deep syrupy low-sharpness rumble for viscous honey drag
        let effectiveForce = max(pullPn, dragPn * 0.85) + albPn * 0.35
        let rawNorm = max(0.0, min(1.0, (effectiveForce - 4.0) / 215.0))
        let intensity: Float = rawNorm > 0.001 ? Float(min(0.96, 0.08 + 0.88 * pow(rawNorm, 0.75))) : 0.0

        let viscNorm = max(0.0, min(1.0, (viscosityCp - 0.7) / 14.0))
        let dragShare = max(0.0, min(1.0, dragPn / max(12.0, effectiveForce)))
        let elecBoost = max(0.0, min(1.0, elecPn / 160.0)) * 0.30
        let sharpness = Float(
            max(0.06, min(0.95, 0.38 + rawNorm * 0.28 + elecBoost - viscNorm * (0.28 + 0.36 * dragShare)))
        )

        // Track barrier unbinding pop: when ligand clears a strong binding peak (> 80 pN) and breaks into plasma
        if pullPn > peakPullDuringGrab {
            peakPullDuringGrab = pullPn
            if pullPn > 95 {
                barrierReleaseFired = false
            }
        }
        var didBreakFree = false
        if !barrierReleaseFired, peakPullDuringGrab >= 80, dispA >= 3.2, pullPn < peakPullDuringGrab * 0.52 {
            barrierReleaseFired = true
            didBreakFree = true
        }

        if supportsCoreHaptics {
            updateContinuousForce(intensity: intensity, sharpness: sharpness)
            fireCoreHapticTransients(
                bondEvent: bondEvent,
                clashExcess: clashExcess,
                albuminSnag: albuminSnag,
                didBreakFree: didBreakFree
            )
        } else {
            fireFallbackFeedback(
                rawNorm: rawNorm,
                bondEvent: bondEvent,
                clashExcess: clashExcess,
                albuminSnag: albuminSnag,
                didBreakFree: didBreakFree
            )
        }
    }

    func stop() {
        watchdogTask?.cancel()
        watchdogTask = nil
        isStreamingActive = false
        peakPullDuringGrab = 0
        barrierReleaseFired = false
        if let player = continuousPlayer {
            let zero = CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: 0.0, relativeTime: 0)
            try? player.sendParameters([zero], atTime: CHHapticTimeImmediate)
            try? player.stop(atTime: CHHapticTimeImmediate)
            continuousPlayer = nil
        }
    }

    private func scheduleWatchdog() {
        watchdogTask?.cancel()
        watchdogTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    private func ensureEngineRunning() -> CHHapticEngine? {
        if engine == nil {
            do {
                let eng = try CHHapticEngine()
                eng.playsHapticsOnly = true
                eng.isAutoShutdownEnabled = true
                eng.stoppedHandler = { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.handleEngineStopped()
                    }
                }
                eng.resetHandler = { [weak self] in
                    Task { @MainActor [weak self] in
                        self?.handleEngineReset()
                    }
                }
                engine = eng
            } catch {
                return nil
            }
        }
        guard let eng = engine else { return nil }
        if !engineRunning {
            do {
                try eng.start()
                engineRunning = true
            } catch {
                return nil
            }
        }
        return eng
    }

    private func handleEngineStopped() {
        engineRunning = false
        continuousPlayer = nil
    }

    private func handleEngineReset() {
        engineRunning = false
        continuousPlayer = nil
    }

    private func updateContinuousForce(intensity: Float, sharpness: Float) {
        guard let eng = ensureEngineRunning() else { return }

        // Restart continuous player seamlessly if none exists or a single drag exceeded 55 s
        if continuousPlayer == nil || Date().timeIntervalSince(continuousStartDate) > 55.0 {
            if let existing = continuousPlayer {
                try? existing.stop(atTime: CHHapticTimeImmediate)
                continuousPlayer = nil
            }
            let event = CHHapticEvent(
                eventType: .hapticContinuous,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 1.0),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.0)
                ],
                relativeTime: 0,
                duration: 60.0
            )
            let initParams = [
                CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: intensity, relativeTime: 0),
                CHHapticDynamicParameter(parameterID: .hapticSharpnessControl, value: sharpness, relativeTime: 0)
            ]
            do {
                let pattern = try CHHapticPattern(events: [event], parameters: initParams)
                let player = try eng.makeAdvancedPlayer(with: pattern)
                try player.start(atTime: CHHapticTimeImmediate)
                continuousPlayer = player
                continuousStartDate = Date()
            } catch {
                continuousPlayer = nil
            }
            return
        }

        guard let player = continuousPlayer else { return }
        let params = [
            CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: intensity, relativeTime: 0),
            CHHapticDynamicParameter(parameterID: .hapticSharpnessControl, value: sharpness, relativeTime: 0)
        ]
        do {
            try player.sendParameters(params, atTime: CHHapticTimeImmediate)
        } catch {
            continuousPlayer = nil
            engineRunning = false
        }
    }

    private func fireCoreHapticTransients(
        bondEvent: Int,
        clashExcess: Double,
        albuminSnag: Bool,
        didBreakFree: Bool
    ) {
        guard let eng = ensureEngineRunning() else { return }
        let now = Date()

        if albuminSnag, now.timeIntervalSince(lastAlbuminPulseDate) >= 0.45 {
            lastAlbuminPulseDate = now
            // Distinct sticky double-thump when Serum Albumin captures the escaping drug
            let e1 = CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.68),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.34)
                ],
                relativeTime: 0
            )
            let e2 = CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.50),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.24)
                ],
                relativeTime: 0.075
            )
            playTransientEvents([e1, e2], on: eng)
        }

        if didBreakFree {
            // Crisp barrier-break release snap as drug escapes into bulk plasma
            let pop = CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.64),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.88)
                ],
                relativeTime: 0
            )
            playTransientEvents([pop], on: eng)
        } else if bondEvent != 0, now.timeIntervalSince(lastBondPulseDate) >= 0.16 {
            lastBondPulseDate = now
            // Bond rupture (-1) feels crisper than bond dock-in (+1)
            let isRupture = bondEvent < 0
            let snap = CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: isRupture ? 0.66 : 0.48),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: isRupture ? 0.92 : 0.74)
                ],
                relativeTime: 0
            )
            playTransientEvents([snap], on: eng)
        }

        if clashExcess > 0.28, now.timeIntervalSince(lastClashPulseDate) >= 0.22 {
            lastClashPulseDate = now
            let bumpIntensity = Float(min(0.95, 0.38 + clashExcess * 0.35))
            let thud = CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: bumpIntensity),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.22)
                ],
                relativeTime: 0
            )
            playTransientEvents([thud], on: eng)
        }
    }

    private func playTransientEvents(_ events: [CHHapticEvent], on eng: CHHapticEngine) {
        do {
            let pattern = try CHHapticPattern(events: events, parameters: [])
            let player = try eng.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            // Non-fatal: continuous force player remains unaffected
        }
    }

    private func fireFallbackFeedback(
        rawNorm: Double,
        bondEvent: Int,
        clashExcess: Double,
        albuminSnag: Bool,
        didBreakFree: Bool
    ) {
        let now = Date()
        if albuminSnag, now.timeIntervalSince(lastAlbuminPulseDate) >= 0.45 {
            lastAlbuminPulseDate = now
            fallbackMedium.impactOccurred(intensity: 0.75)
        } else if didBreakFree || (bondEvent != 0 && now.timeIntervalSince(lastBondPulseDate) >= 0.18) {
            lastBondPulseDate = now
            fallbackLight.impactOccurred(intensity: didBreakFree ? 0.85 : 0.60)
        } else if clashExcess > 0.30, now.timeIntervalSince(lastClashPulseDate) >= 0.24 {
            lastClashPulseDate = now
            fallbackRigid.impactOccurred(intensity: CGFloat(min(1.0, 0.35 + clashExcess * 0.35)))
        } else if rawNorm > 0.22, now.timeIntervalSince(lastFallbackPulseDate) >= max(0.11, 0.34 - rawNorm * 0.22) {
            lastFallbackPulseDate = now
            fallbackLight.impactOccurred(intensity: CGFloat(min(0.95, 0.22 + rawNorm * 0.72)))
        }
    }
}

// MARK: - Native Audio-Synced WKWebView for 168-Model Molecular Cinema, 1,604-PDB Atlas, 100 Mechanism Lab, Pocket Lab & Studio

private struct MolecularWebView: UIViewRepresentable {
    let target: MolecularViewerTarget
    let player: AudioPlayerEngine
    let isLandscapeTheater: Bool
    let showLandscapeControls: Bool
    let libraryToggleTrigger: Int
    let onReady: () -> Void
    let onSelectedURLChange: (URL, String?) -> Void
    let onSeekAudio: (String?, Int?, Double) -> Void

    private enum WebPageHost: Equatable {
        case cinema, mechanism, studio, pocketLab
    }

    private static func hostKind(for target: MolecularViewerTarget) -> WebPageHost {
        if target.isPocketLab { return .pocketLab }
        if target.isMechanism { return .mechanism }
        if target.isStudio { return .studio }
        return .cinema
    }

    /// Injected into main frame and nested iframes so landscape mode turns 3D Cinema,
    /// Mechanism Lab 36f Rigs, 1,604-PDB Atlas & Unified Studio into true edge-to-edge widescreen.
    private static let landscapeTheaterUserScriptSource: String = #"""
    (function () {
      if (window.__resonanceLandscapeBridgeInstalled) return;
      window.__resonanceLandscapeBridgeInstalled = true;
      window.__resonanceViewers = window.__resonanceViewers || [];
      window.__resonanceLandscapeState = window.__resonanceLandscapeState || { enabled: false, showControls: false };

      var STYLE_ID = 'resonance-ios-landscape-style';
      var CSS = [
        'html.ios-landscape-theater, body.ios-landscape-theater {',
        '  margin: 0 !important; padding: 0 !important;',
        '  width: 100vw !important; height: 100vh !important; min-height: 0 !important;',
        '  overflow: hidden !important; background: #030710 !important;',
        '}',
        /* 1. Molecular Cinema / 80nm Showcases / 1,604-PDB Atlas */
        'body.ios-landscape-theater .topbar,',
        'body.ios-landscape-theater .ep-header,',
        'body.ios-landscape-theater .stage-toolbar,',
        'body.ios-landscape-theater .stage-dock,',
        'body.ios-landscape-theater .side-panel,',
        'body.ios-landscape-theater .transport-card,',
        'body.ios-landscape-theater .strip-head,',
        'body.ios-landscape-theater .stage-strip {',
        '  display: none !important;',
        '}',
        'body.ios-landscape-theater .cinema-shell,',
        'body.ios-landscape-theater .wrap,',
        'body.ios-landscape-theater .stage-grid,',
        'body.ios-landscape-theater .stage-col {',
        '  padding: 0 !important; margin: 0 !important; gap: 0 !important;',
        '  max-width: none !important; width: 100vw !important; height: 100vh !important; min-height: 0 !important;',
        '}',
        'body.ios-landscape-theater .viewport-card {',
        '  position: fixed !important; inset: 0 !important;',
        '  width: 100vw !important; height: 100vh !important; max-width: none !important;',
        '  aspect-ratio: auto !important; border: none !important; border-radius: 0 !important;',
        '  box-shadow: none !important; z-index: 10 !important; background: #030710 !important;',
        '}',
        'body.ios-landscape-theater .viewport-card #viewer3d {',
        '  width: 100% !important; height: 100% !important;',
        '}',
        'body.ios-landscape-theater .viewport-card .video-layer {',
        '  object-fit: contain !important; background: #000 !important;',
        '}',
        'body.ios-landscape-theater .scale-hud {',
        '  left: max(14px, env(safe-area-inset-left)) !important;',
        '  bottom: max(10px, env(safe-area-inset-bottom)) !important;',
        '}',
        'body.ios-landscape-theater .subunit-hud {',
        '  right: max(14px, env(safe-area-inset-right)) !important;',
        '  top: max(48px, env(safe-area-inset-top)) !important;',
        '}',
        'body.ios-landscape-theater .model-sidebar {',
        '  top: 0 !important; z-index: 80 !important;',
        '  padding-left: max(12px, env(safe-area-inset-left)) !important;',
        '}',
        'body.ios-landscape-theater .drawer-backdrop {',
        '  z-index: 70 !important;',
        '}',
        'body.ios-landscape-theater.ios-landscape-controls .stage-toolbar {',
        '  display: flex !important; position: fixed !important;',
        '  left: max(12px, env(safe-area-inset-left)) !important;',
        '  right: max(12px, env(safe-area-inset-right)) !important;',
        '  bottom: max(10px, env(safe-area-inset-bottom)) !important;',
        '  z-index: 35 !important; padding: 6px 10px !important; border-radius: 12px !important;',
        '  background: rgba(7, 11, 20, 0.86) !important;',
        '  backdrop-filter: blur(12px) !important; -webkit-backdrop-filter: blur(12px) !important;',
        '  border: 1px solid rgba(56, 189, 248, 0.38) !important;',
        '  flex-wrap: nowrap !important; overflow-x: auto !important; -webkit-overflow-scrolling: touch !important;',
        '}',
        'body.ios-landscape-theater.ios-landscape-controls .stage-toolbar .mode-badge { display: none !important; }',
        'body.ios-landscape-theater.ios-landscape-controls .stage-toolbar .toolbar-actions {',
        '  flex-wrap: nowrap !important; white-space: nowrap !important;',
        '}',
        'body.ios-landscape-theater.ios-landscape-controls .scale-hud {',
        '  bottom: max(58px, calc(env(safe-area-inset-bottom) + 50px)) !important;',
        '}',
        /* 2. Mechanism Lab Pro (100 Live 36-Frame Atomic Rigs + Split Compare) */
        'body.ios-landscape-theater header.topbar,',
        'body.ios-landscape-theater .hero-header,',
        'body.ios-landscape-theater main.lab-shell .card-head,',
        'body.ios-landscape-theater main.lab-shell .mol-controls,',
        'body.ios-landscape-theater main.lab-shell .disp-panel,',
        'body.ios-landscape-theater main.lab-shell .step-strip,',
        'body.ios-landscape-theater main.lab-shell .legend-bar,',
        'body.ios-landscape-theater main.lab-shell .companion-grid,',
        'body.ios-landscape-theater main.lab-shell aside.playlist-rail,',
        'body.ios-landscape-theater .roadmap-section,',
        'body.ios-landscape-theater main.lab-shell .split-bar {',
        '  display: none !important;',
        '}',
        'body.ios-landscape-theater main.lab-shell,',
        'body.ios-landscape-theater main.lab-shell .stage-col,',
        'body.ios-landscape-theater main.lab-shell .card {',
        '  padding: 0 !important; margin: 0 !important; border: none !important; border-radius: 0 !important;',
        '  box-shadow: none !important; background: #030710 !important;',
        '  width: 100vw !important; height: 100vh !important; max-width: none !important;',
        '}',
        'body.ios-landscape-theater main.lab-shell #viewer3d:not(.hidden) {',
        '  position: fixed !important; inset: 0 !important;',
        '  width: 100vw !important; height: 100vh !important;',
        '  border: none !important; border-radius: 0 !important; z-index: 10 !important;',
        '}',
        'body.ios-landscape-theater main.lab-shell #hudStatus {',
        '  left: max(14px, env(safe-area-inset-left)) !important;',
        '  bottom: max(10px, env(safe-area-inset-bottom)) !important;',
        '}',
        'body.ios-landscape-theater main.lab-shell #splitStage:not(.hidden) {',
        '  position: fixed !important; inset: 0 !important;',
        '  width: 100vw !important; height: 100vh !important; z-index: 10 !important; gap: 0 !important;',
        '}',
        'body.ios-landscape-theater main.lab-shell #splitStage .split-grid {',
        '  grid-template-columns: repeat(2, minmax(0, 1fr)) !important; gap: 4px !important;',
        '  width: 100vw !important; height: 100vh !important;',
        '}',
        'body.ios-landscape-theater main.lab-shell #splitStage .split-pane {',
        '  border-radius: 0 !important; height: 100vh !important;',
        '}',
        'body.ios-landscape-theater main.lab-shell #splitStage .split-canvas {',
        '  height: 100vh !important;',
        '}',
        'body.ios-landscape-theater main.lab-shell #splitStage .split-pane:first-child .split-badge {',
        '  left: max(12px, env(safe-area-inset-left)) !important;',
        '}',
        'body.ios-landscape-theater.ios-landscape-controls main.lab-shell .mol-controls {',
        '  display: flex !important; position: fixed !important;',
        '  left: max(12px, env(safe-area-inset-left)) !important;',
        '  right: max(12px, env(safe-area-inset-right)) !important;',
        '  bottom: max(10px, env(safe-area-inset-bottom)) !important;',
        '  z-index: 35 !important; margin: 0 !important; padding: 6px 10px !important; border-radius: 12px !important;',
        '  background: rgba(5, 9, 20, 0.86) !important;',
        '  backdrop-filter: blur(12px) !important; -webkit-backdrop-filter: blur(12px) !important;',
        '  border: 1px solid rgba(56, 189, 248, 0.38) !important;',
        '  flex-wrap: nowrap !important; overflow-x: auto !important; -webkit-overflow-scrolling: touch !important;',
        '}',
        'body.ios-landscape-theater.ios-landscape-controls main.lab-shell .mol-controls input[type=range] {',
        '  min-width: 110px !important;',
        '}',
        'body.ios-landscape-theater.ios-landscape-controls main.lab-shell #hudStatus {',
        '  bottom: max(60px, calc(env(safe-area-inset-bottom) + 52px)) !important;',
        '}',
        /* 3. Unified Molecular Cinema Studio */
        'body.ios-landscape-theater .studio-bar,',
        'body.ios-landscape-theater main.studio-shell .mol-header,',
        'body.ios-landscape-theater main.studio-shell .mode-ribbon,',
        'body.ios-landscape-theater main.studio-shell .sub-toolbar,',
        'body.ios-landscape-theater main.studio-shell .details-card,',
        'body.ios-landscape-theater main.studio-shell aside.rail-col {',
        '  display: none !important;',
        '}',
        'body.ios-landscape-theater #iframePortalWrap.visible {',
        '  position: fixed !important; inset: 0 !important;',
        '  width: 100vw !important; height: 100vh !important; min-height: 0 !important; z-index: 10 !important;',
        '}',
        'body.ios-landscape-theater main.studio-shell,',
        'body.ios-landscape-theater main.studio-shell .stage-col,',
        'body.ios-landscape-theater main.studio-shell .card {',
        '  padding: 0 !important; margin: 0 !important; border: none !important; border-radius: 0 !important;',
        '  box-shadow: none !important; background: #030710 !important;',
        '  width: 100vw !important; height: 100vh !important; max-width: none !important;',
        '}',
        'body.ios-landscape-theater main.studio-shell .stage-viewport,',
        'body.ios-landscape-theater main.studio-shell .video-pane,',
        'body.ios-landscape-theater main.studio-shell .morph-pane,',
        'body.ios-landscape-theater main.studio-shell .embed-pane {',
        '  position: fixed !important; inset: 0 !important;',
        '  width: 100vw !important; height: 100vh !important; aspect-ratio: auto !important; z-index: 10 !important;',
        '}',
        'body.ios-landscape-theater main.studio-shell .morph-hud { display: none !important; }',
        'body.ios-landscape-theater.ios-landscape-controls main.studio-shell .mode-ribbon {',
        '  display: flex !important; position: fixed !important;',
        '  left: max(12px, env(safe-area-inset-left)) !important;',
        '  right: max(12px, env(safe-area-inset-right)) !important;',
        '  bottom: max(10px, env(safe-area-inset-bottom)) !important;',
        '  z-index: 35 !important; border-radius: 12px !important;',
        '  background: rgba(7, 11, 20, 0.88) !important;',
        '  backdrop-filter: blur(12px) !important; -webkit-backdrop-filter: blur(12px) !important;',
        '  border: 1px solid rgba(56, 189, 248, 0.38) !important;',
        '  flex-wrap: nowrap !important; overflow-x: auto !important;',
        '}',
        'body.ios-landscape-theater.ios-landscape-controls main.studio-shell .morph-hud {',
        '  display: flex !important;',
        '  left: max(12px, env(safe-area-inset-left)) !important;',
        '  right: max(12px, env(safe-area-inset-right)) !important;',
        '  bottom: max(62px, calc(env(safe-area-inset-bottom) + 52px)) !important;',
        '  z-index: 34 !important;',
        '}',
        /* 4. Haptic Pocket Force, Blood pH & Viscosity Lab (Portrait + Landscape Clean Native Polish) */
        'body.res-pocket-native .pl-brand,',
        'body.res-pocket-native #pl-custom-pdb,',
        'body.res-pocket-native #pl-load-pdb-btn,',
        'body.res-pocket-native #pl-open-3d-btn {',
        '  display: none !important;',
        '}',
        'body.res-pocket-native .pl-shell { padding: 6px 8px 16px 8px !important; gap: 8px !important; }',
        'body.res-pocket-native .pl-topbar {',
        '  padding: 6px 8px !important; border-radius: 12px !important;',
        '}',
        'body.res-pocket-native .pl-picker-row {',
        '  width: 100% !important; flex-wrap: nowrap !important; overflow-x: auto !important;',
        '  -webkit-overflow-scrolling: touch !important; gap: 6px !important;',
        '}',
        'body.res-pocket-native .pl-select { max-width: 185px !important; padding: 5px 8px !important; font-size: 0.72rem !important; }',
        'body.res-pocket-native .pl-btn { padding: 5px 9px !important; font-size: 0.71rem !important; white-space: nowrap !important; flex-shrink: 0 !important; }',
        'body.res-pocket-native #pl-stage-wrap { height: clamp(330px, 50vh, 470px) !important; }',
        'body.res-pocket-native #pl-stage-wrap .pl-hud-tl { top: 7px !important; left: 7px !important; right: 7px !important; gap: 4px !important; }',
        'body.res-pocket-native #pl-stage-wrap .pl-hud-pill-group { gap: 4px !important; }',
        'body.res-pocket-native #pl-stage-wrap .pl-hud-chip { padding: 3px 7px !important; font-size: 0.65rem !important; }',
        'body.res-pocket-native .res-pl-zoom-btn {',
        '  min-width: 28px !important; justify-content: center !important; padding: 4px 8px !important;',
        '  font-size: 0.85rem !important; font-weight: 900 !important;',
        '}',
        /* Docked Glove Tension & Legend BELOW the 3D canvas so ZERO overlay ever sits on top of molecules! */
        'body.res-pocket-native .res-pl-telemetry-dock {',
        '  display: flex !important; flex-direction: column !important; gap: 6px !important;',
        '  width: 100% !important;',
        '}',
        'body.res-pocket-native .res-pl-telemetry-dock .pl-hud-bottom {',
        '  position: static !important; left: auto !important; right: auto !important; bottom: auto !important;',
        '  display: flex !important; flex-direction: column !important; align-items: stretch !important;',
        '  gap: 6px !important; pointer-events: auto !important;',
        '}',
        'body.res-pocket-native .res-pl-telemetry-dock .pl-force-meter {',
        '  width: 100% !important; min-width: 0 !important; padding: 8px 11px !important;',
        '}',
        'body.res-pocket-native .res-pl-telemetry-dock .pl-legend {',
        '  width: 100% !important; padding: 6px 10px !important; font-size: 0.65rem !important; gap: 6px 10px !important;',
        '}',
        /* Landscape Theater Mode for Pocket Lab */
        'body.ios-landscape-theater .pl-topbar,',
        'body.ios-landscape-theater aside.pl-rail {',
        '  display: none !important;',
        '}',
        'body.ios-landscape-theater .pl-shell {',
        '  padding: 0 !important; margin: 0 !important; gap: 0 !important;',
        '  max-width: none !important; width: 100vw !important; height: 100vh !important;',
        '}',
        'body.ios-landscape-theater .pl-grid {',
        '  gap: 0 !important; width: 100vw !important; height: 100vh !important;',
        '}',
        'body.ios-landscape-theater #pl-stage-wrap {',
        '  position: fixed !important; inset: 0 !important;',
        '  width: 100vw !important; height: 100vh !important; max-width: none !important;',
        '  border: none !important; border-radius: 0 !important; z-index: 10 !important;',
        '}',
        'body.ios-landscape-theater #pl-stage-wrap .pl-hud-tl {',
        '  left: max(12px, env(safe-area-inset-left)) !important;',
        '  right: max(12px, env(safe-area-inset-right)) !important;',
        '  top: max(10px, env(safe-area-inset-top)) !important;',
        '}',
        /* In Landscape, show only a compact corner force readout pill (hide bulky legend/bar so molecules stay unobstructed) */
        'body.ios-landscape-theater .res-pl-telemetry-dock {',
        '  position: fixed !important;',
        '  left: max(12px, env(safe-area-inset-left)) !important;',
        '  bottom: max(8px, env(safe-area-inset-bottom)) !important;',
        '  width: auto !important; max-width: 280px !important; z-index: 22 !important;',
        '  pointer-events: none !important;',
        '}',
        'body.ios-landscape-theater .res-pl-telemetry-dock .pl-legend,',
        'body.ios-landscape-theater .res-pl-telemetry-dock .pl-fm-bar-bg,',
        'body.ios-landscape-theater .res-pl-telemetry-dock .pl-fm-row > span:first-child {',
        '  display: none !important;',
        '}',
        'body.ios-landscape-theater .res-pl-telemetry-dock .pl-force-meter {',
        '  padding: 5px 10px !important; border-radius: 999px !important;',
        '  background: rgba(4, 9, 22, 0.72) !important; display: flex !important; align-items: center !important; gap: 8px !important;',
        '}',
        'body.ios-landscape-theater .res-pl-telemetry-dock .pl-fm-val { font-size: 0.92rem !important; }',
        'body.ios-landscape-theater .res-pl-telemetry-dock .pl-fm-sub { gap: 6px !important; font-size: 0.62rem !important; }',
        'body.ios-landscape-theater.ios-landscape-controls .pl-grid {',
        '  display: grid !important;',
        '  grid-template-columns: minmax(0, 1fr) 310px !important;',
        '  width: 100vw !important; height: 100vh !important; gap: 0 !important;',
        '}',
        'body.ios-landscape-theater.ios-landscape-controls #pl-stage-wrap {',
        '  position: relative !important; inset: auto !important;',
        '  width: 100% !important; height: 100vh !important;',
        '}',
        'body.ios-landscape-theater.ios-landscape-controls aside.pl-rail {',
        '  display: flex !important; flex-direction: column !important;',
        '  height: 100vh !important; overflow-y: auto !important; -webkit-overflow-scrolling: touch !important;',
        '  padding: 10px max(12px, env(safe-area-inset-right)) max(12px, env(safe-area-inset-bottom)) 10px !important;',
        '  background: rgba(6, 11, 24, 0.96) !important; border-left: 1px solid rgba(56, 189, 248, 0.28) !important;',
        '  z-index: 25 !important;',
        '}'
      ].join('\n');

      function injectStyle() {
        if (document.getElementById(STYLE_ID)) return;
        var st = document.createElement('style');
        st.id = STYLE_ID;
        st.textContent = CSS;
        (document.head || document.documentElement).appendChild(st);
      }

      function enhancePocketLab() {
        try {
          var canvas = document.getElementById('pl-canvas');
          var stageWrap = document.getElementById('pl-stage-wrap');
          if (!canvas || !stageWrap) return;
          if (document.body) document.body.classList.add('res-pocket-native');

          // 1. Move Glove Tension & Legend cleanly BELOW the 3D canvas so molecules are never obscured
          var hudBottom = stageWrap.querySelector('.pl-hud-bottom');
          if (hudBottom && !hudBottom.__resDocked) {
            hudBottom.__resDocked = true;
            var dock = document.createElement('div');
            dock.className = 'res-pl-telemetry-dock';
            dock.appendChild(hudBottom);
            stageWrap.insertAdjacentElement('afterend', dock);
          }

          // 2. Add one-handed Zoom Out / Zoom In buttons in the top pill row
          var firstGroup = stageWrap.querySelector('.pl-hud-tl .pl-hud-pill-group');
          if (firstGroup && !document.getElementById('res-pl-zoom-in')) {
            var zoomOut = document.createElement('button');
            zoomOut.type = 'button';
            zoomOut.id = 'res-pl-zoom-out';
            zoomOut.className = 'pl-btn res-pl-zoom-btn';
            zoomOut.setAttribute('aria-label', 'Zoom Out');
            zoomOut.textContent = '−';
            zoomOut.addEventListener('click', function () {
              canvas.dispatchEvent(new WheelEvent('wheel', { deltaY: 180, cancelable: true }));
            });

            var zoomIn = document.createElement('button');
            zoomIn.type = 'button';
            zoomIn.id = 'res-pl-zoom-in';
            zoomIn.className = 'pl-btn res-pl-zoom-btn';
            zoomIn.setAttribute('aria-label', 'Zoom In');
            zoomIn.textContent = '+';
            zoomIn.addEventListener('click', function () {
              canvas.dispatchEvent(new WheelEvent('wheel', { deltaY: -180, cancelable: true }));
            });

            var orbitBtn = document.getElementById('pl-mode-orbit');
            if (orbitBtn && orbitBtn.nextSibling) {
              firstGroup.insertBefore(zoomOut, orbitBtn.nextSibling);
              firstGroup.insertBefore(zoomIn, zoomOut.nextSibling);
            } else {
              firstGroup.appendChild(zoomOut);
              firstGroup.appendChild(zoomIn);
            }
          }

          // 3. Add smooth Two-Finger Pinch-to-Zoom on the 3D Pocket Canvas (routes to native wheel camera zoom)
          if (!canvas.__resPinchBound) {
            canvas.__resPinchBound = true;
            var pinching = false;
            var lastPinchDist = 0;
            var pinchEndTs = 0;
            var activePointers = {};

            function activePointerCount() {
              return Object.keys(activePointers).length;
            }

            function touchDist(t0, t1) {
              var dx = t0.clientX - t1.clientX;
              var dy = t0.clientY - t1.clientY;
              return Math.sqrt(dx * dx + dy * dy);
            }

            canvas.addEventListener('pointerdown', function (ev) {
              activePointers[ev.pointerId] = true;
              if (pinching || activePointerCount() >= 2) {
                ev.stopImmediatePropagation();
                try {
                  canvas.dispatchEvent(new PointerEvent('pointercancel', { bubbles: false }));
                } catch (e) {}
              }
            }, true);

            canvas.addEventListener('pointermove', function (ev) {
              if (pinching || activePointerCount() >= 2 || (performance.now() - pinchEndTs) < 80) {
                ev.stopImmediatePropagation();
              }
            }, true);

            function clearPointer(ev) {
              delete activePointers[ev.pointerId];
            }
            canvas.addEventListener('pointerup', clearPointer, true);
            canvas.addEventListener('pointercancel', clearPointer, true);

            canvas.addEventListener('touchstart', function (ev) {
              if (ev.touches && ev.touches.length === 2) {
                pinching = true;
                lastPinchDist = touchDist(ev.touches[0], ev.touches[1]);
                ev.preventDefault();
                ev.stopImmediatePropagation();
                try {
                  canvas.dispatchEvent(new PointerEvent('pointercancel', { bubbles: false }));
                } catch (e) {}
              }
            }, { passive: false, capture: true });

            canvas.addEventListener('touchmove', function (ev) {
              if (ev.touches && ev.touches.length === 2) {
                var d = touchDist(ev.touches[0], ev.touches[1]);
                if (pinching && lastPinchDist > 0) {
                  var delta = lastPinchDist - d;
                  if (Math.abs(delta) > 0.5) {
                    canvas.dispatchEvent(new WheelEvent('wheel', { deltaY: delta * 2.4, cancelable: true }));
                  }
                }
                pinching = true;
                lastPinchDist = d;
                ev.preventDefault();
                ev.stopImmediatePropagation();
              } else if (pinching || (performance.now() - pinchEndTs) < 80) {
                ev.preventDefault();
              }
            }, { passive: false, capture: true });

            function endPinch(ev) {
              if (pinching && (!ev.touches || ev.touches.length < 2)) {
                pinching = false;
                lastPinchDist = 0;
                pinchEndTs = performance.now();
              }
            }
            canvas.addEventListener('touchend', endPinch, { passive: true, capture: true });
            canvas.addEventListener('touchcancel', endPinch, { passive: true, capture: true });
          }

          // 4. Wrap DeepDivePocketPhysics.stepSimulation to stream true continuous biophysical
          // forces to CoreHaptics ONLY while actively grabbing/pulling (eliminates resting metronome).
          var phys = window.DeepDivePocketPhysics;
          if (phys && typeof phys.stepSimulation === 'function' && !phys.__resHapticWrapped) {
            var origStep = phys.stepSimulation;
            phys.__resHapticWrapped = true;

            var lastState = null;
            var lastPdb = '';
            var restClashBaseline = 0;
            var restSamples = 0;
            var wasActive = false;
            var lastStreamTs = 0;
            var lastBondCount = 0;
            var lastBondEventTs = 0;
            var wasSnagged = false;
            var lastSnagTs = 0;

            function postForce(payload) {
              try {
                if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.resonanceBridge) {
                  window.webkit.messageHandlers.resonanceBridge.postMessage(payload);
                }
              } catch (err) {}
            }

            function stopForceStream() {
              if (wasActive) {
                wasActive = false;
                postForce({ type: 'CRPPocketForceStream', active: false });
              }
            }

            window.addEventListener('pagehide', stopForceStream);
            document.addEventListener('visibilitychange', function () {
              if (document.hidden) stopForceStream();
            });

            phys.stepSimulation = function (pocket, state, env, dt) {
              var out = origStep.apply(this, arguments);
              try {
                if (!state) return out;
                var pdbKey = (pocket && pocket.pdb) ? String(pocket.pdb) : '';
                if (state !== lastState || pdbKey !== lastPdb) {
                  stopForceStream();
                  lastState = state;
                  lastPdb = pdbKey;
                  restClashBaseline = 0;
                  restSamples = 0;
                  lastBondCount = state.activeBonds ? state.activeBonds.length : 0;
                  lastBondEventTs = 0;
                  wasSnagged = false;
                  lastSnagTs = 0;
                  lastStreamTs = 0;
                }

                var active = !!(state.grabbed || (env && env.autoPull));
                var bCnt = state.activeBonds ? state.activeBonds.length : 0;

                if (!active) {
                  var sc = Number(state.stericClash) || 0;
                  restClashBaseline = restSamples === 0 ? sc : (restClashBaseline * 0.85 + sc * 0.15);
                  restSamples++;
                  lastBondCount = bCnt;
                  wasSnagged = !!state.snaggedByAlbumin;
                  stopForceStream();
                  return out;
                }

                var nowTs = performance.now();
                var bondEvent = 0;
                if (bCnt !== lastBondCount && (nowTs - lastBondEventTs) >= 165) {
                  bondEvent = bCnt < lastBondCount ? -1 : 1;
                  lastBondCount = bCnt;
                  lastBondEventTs = nowTs;
                }

                var snaggedNow = !!state.snaggedByAlbumin;
                var albuminSnag = false;
                if (snaggedNow && !wasSnagged && (nowTs - lastSnagTs) >= 450) {
                  albuminSnag = true;
                  lastSnagTs = nowTs;
                }
                wasSnagged = snaggedNow;

                var forceImmediate = !wasActive || bondEvent !== 0 || albuminSnag;
                if (forceImmediate || (nowTs - lastStreamTs) >= 35) {
                  lastStreamTs = nowTs;
                  wasActive = true;
                  var pos = state.pos || [0, 0, 0];
                  var dispA = Math.sqrt(pos[0] * pos[0] + pos[1] * pos[1] + pos[2] * pos[2]);
                  var clashFloor = Math.max(0.50, restClashBaseline + 0.40);
                  var clashExcess = Math.max(0, (Number(state.stericClash) || 0) - clashFloor);
                  postForce({
                    type: 'CRPPocketForceStream',
                    active: true,
                    pullPn: +(Number(state.fHandMag) || 0).toFixed(1),
                    dragPn: +(Number(state.fDragMag) || 0).toFixed(1),
                    elecPn: +(Number(state.fElecMag) || 0).toFixed(1),
                    albPn: +(Number(state.fAlbuminMag) || 0).toFixed(1),
                    viscosityCp: +(env && typeof env.viscosityCp === 'number' ? env.viscosityCp : 3.8).toFixed(2),
                    dispA: +dispA.toFixed(2),
                    clashExcess: +clashExcess.toFixed(2),
                    bondEvent: bondEvent,
                    albuminSnag: albuminSnag
                  });
                }
              } catch (err) {}
              return out;
            };
          }
        } catch (e) {}
      }

      function wrap3Dmol() {
        try {
          if (window.$3Dmol && typeof window.$3Dmol.createViewer === 'function' && !window.$3Dmol.__resWrapped) {
            var orig = window.$3Dmol.createViewer;
            window.$3Dmol.createViewer = function () {
              var v = orig.apply(this, arguments);
              if (v && window.__resonanceViewers.indexOf(v) === -1) {
                window.__resonanceViewers.push(v);
              }
              setTimeout(function () {
                try { if (v && typeof v.resize === 'function') { v.resize(); v.render(); } } catch (e) {}
              }, 120);
              return v;
            };
            window.$3Dmol.__resWrapped = true;
          }
        } catch (e) {}
      }

      function resizeAllViewers() {
        try { window.dispatchEvent(new Event('resize')); } catch (e) {}
        try {
          if (window.__resonanceReceiveMessage) {
            window.__resonanceReceiveMessage({ type: 'CRPCinemaResize' });
          }
        } catch (e) {}
        try {
          var list = window.__resonanceViewers || [];
          for (var i = 0; i < list.length; i++) {
            var v = list[i];
            if (v && typeof v.resize === 'function') {
              try { v.resize(); v.render(); } catch (err) {}
            }
          }
        } catch (e) {}
        try {
          if (window.$3Dmol && window.$3Dmol.viewers) {
            var keys = Object.keys(window.$3Dmol.viewers);
            for (var k = 0; k < keys.length; k++) {
              var vw = window.$3Dmol.viewers[keys[k]];
              if (vw && typeof vw.resize === 'function') {
                try { vw.resize(); vw.render(); } catch (err) {}
              }
            }
          }
        } catch (e) {}
      }

      function syncChildIframes(enabled, showControls) {
        var frames = document.querySelectorAll('iframe');
        for (var i = 0; i < frames.length; i++) {
          (function (fr) {
            try {
              if (fr.contentWindow && typeof fr.contentWindow.__resonanceSetLandscapeTheater === 'function') {
                fr.contentWindow.__resonanceSetLandscapeTheater(enabled, showControls);
              }
            } catch (e) {}
            if (!fr.__resBound) {
              fr.__resBound = true;
              fr.addEventListener('load', function () {
                try {
                  var st = window.__resonanceLandscapeState || { enabled: false, showControls: false };
                  if (fr.contentWindow && typeof fr.contentWindow.__resonanceSetLandscapeTheater === 'function') {
                    fr.contentWindow.__resonanceSetLandscapeTheater(st.enabled, st.showControls);
                  }
                } catch (e) {}
              });
            }
          })(frames[i]);
        }
      }

      window.__resonanceSetLandscapeTheater = function (enabled, showControls) {
        var en = !!enabled;
        var sc = !!showControls;
        window.__resonanceLandscapeState = { enabled: en, showControls: sc };
        injectStyle();
        enhancePocketLab();
        wrap3Dmol();
        if (document.documentElement) {
          document.documentElement.classList.toggle('ios-landscape-theater', en);
        }
        if (document.body) {
          document.body.classList.toggle('ios-landscape-theater', en);
          document.body.classList.toggle('ios-landscape-controls', en && sc);
        }
        if (en) {
          try { window.scrollTo(0, 0); } catch (e) {}
        }
        syncChildIframes(en, sc);
        resizeAllViewers();
        setTimeout(resizeAllViewers, 90);
        setTimeout(resizeAllViewers, 260);
        setTimeout(resizeAllViewers, 520);
      };

      window.__resonanceToggleLibrary = function () {
        var btn = document.getElementById('browseAllBtn');
        if (btn) {
          btn.click();
          return;
        }
        var frames = document.querySelectorAll('iframe');
        for (var i = 0; i < frames.length; i++) {
          try {
            if (frames[i].contentWindow && typeof frames[i].contentWindow.__resonanceToggleLibrary === 'function') {
              frames[i].contentWindow.__resonanceToggleLibrary();
              return;
            }
          } catch (e) {}
        }
      };

      injectStyle();
      enhancePocketLab();
      wrap3Dmol();
      try {
        if (window.parent && window.parent !== window && window.parent.__resonanceLandscapeState) {
          var ps = window.parent.__resonanceLandscapeState;
          window.__resonanceSetLandscapeTheater(ps.enabled, ps.showControls);
        }
      } catch (e) {}
    })();
    """#

    func makeCoordinator() -> Coordinator {
        Coordinator(
            player: player,
            onReady: onReady,
            onSelectedURLChange: onSelectedURLChange,
            onSeekAudio: onSeekAudio
        )
    }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = .all

        let ucc = WKUserContentController()
        ucc.add(WeakScriptMessageHandler(context.coordinator), name: "resonanceBridge")
        let landscapeScript = WKUserScript(
            source: Self.landscapeTheaterUserScriptSource,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: false
        )
        ucc.addUserScript(landscapeScript)
        cfg.userContentController = ucc

        let webView = WKWebView(frame: .zero, configuration: cfg)
        let bg = UIColor(red: 0.024, green: 0.039, blue: 0.078, alpha: 1.0) // #060a14
        webView.isOpaque = false
        webView.backgroundColor = bg
        webView.scrollView.backgroundColor = bg
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.bounces = !isLandscapeTheater
        webView.navigationDelegate = context.coordinator

        context.coordinator.attach(webView: webView)
        context.coordinator.updateLandscape(enabled: isLandscapeTheater, showControls: showLandscapeControls, force: true)
        context.coordinator.load(target: target)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onReady = onReady
        context.coordinator.onSelectedURLChange = onSelectedURLChange
        context.coordinator.onSeekAudio = onSeekAudio
        context.coordinator.load(target: target)
        context.coordinator.updateLandscape(enabled: isLandscapeTheater, showControls: showLandscapeControls, force: false)
        context.coordinator.handleLibraryToggleIfNeeded(trigger: libraryToggleTrigger)
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        coordinator.detach(from: uiView)
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        private weak var webView: WKWebView?
        private let player: AudioPlayerEngine
        private var timeCancellable: AnyCancellable?
        private var lastLoadedTargetId: String = ""
        private var loadedHost: WebPageHost? = nil
        private var isPageReady: Bool = false
        private var lastSyncTimestamp: Date = .distantPast
        private var isLandscapeTheater: Bool = false
        private var showLandscapeControls: Bool = false
        private var lastLibraryToggleTrigger: Int = 0

        var onReady: () -> Void
        var onSelectedURLChange: (URL, String?) -> Void
        var onSeekAudio: (String?, Int?, Double) -> Void

        init(
            player: AudioPlayerEngine,
            onReady: @escaping () -> Void,
            onSelectedURLChange: @escaping (URL, String?) -> Void,
            onSeekAudio: @escaping (String?, Int?, Double) -> Void
        ) {
            self.player = player
            self.onReady = onReady
            self.onSelectedURLChange = onSelectedURLChange
            self.onSeekAudio = onSeekAudio
        }

        func attach(webView: WKWebView) {
            self.webView = webView
            timeCancellable = player.clock.$currentTime
                .receive(on: DispatchQueue.main)
                .sink { [weak self] sec in
                    self?.pushTimeIfNeeded(sec, force: false)
                }
        }

        func detach(from webView: WKWebView) {
            PocketHapticForceEngine.shared.stop()
            timeCancellable?.cancel()
            timeCancellable = nil
            webView.configuration.userContentController.removeScriptMessageHandler(forName: "resonanceBridge")
            webView.navigationDelegate = nil
            self.webView = nil
        }

        func updateLandscape(enabled: Bool, showControls: Bool, force: Bool) {
            let changed = (enabled != isLandscapeTheater) || (showControls != showLandscapeControls)
            isLandscapeTheater = enabled
            showLandscapeControls = showControls
            guard changed || force, let webView else { return }
            webView.scrollView.bounces = !enabled
            if enabled {
                webView.scrollView.setContentOffset(.zero, animated: false)
            }
            applyLandscapeJS()
        }

        func handleLibraryToggleIfNeeded(trigger: Int) {
            guard trigger != lastLibraryToggleTrigger else { return }
            lastLibraryToggleTrigger = trigger
            webView?.evaluateJavaScript("if (window.__resonanceToggleLibrary) { window.__resonanceToggleLibrary(); }", completionHandler: nil)
        }

        private func applyLandscapeJS() {
            guard let webView else { return }
            let en = isLandscapeTheater ? "true" : "false"
            let sc = showLandscapeControls ? "true" : "false"
            let js = "if (window.__resonanceSetLandscapeTheater) { window.__resonanceSetLandscapeTheater(\(en), \(sc)); }"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        func load(target: MolecularViewerTarget) {
            guard let webView else { return }
            guard target.id != lastLoadedTargetId else { return }
            PocketHapticForceEngine.shared.stop()
            let nextHost = MolecularWebView.hostKind(for: target)
            let prevHost = loadedHost
            lastLoadedTargetId = target.id
            loadedHost = nextHost

            if isPageReady, prevHost == nextHost, nextHost != .studio {
                var payload: [String: Any] = [
                    "type": "CRPCinemaLoad",
                    "driveId": target.driveId ?? player.activeEpisode?.driveId ?? "",
                    "currentTime": player.clock.currentTime
                ]
                switch target.kind {
                case .hero(let slug, _, _):
                    payload["slug"] = slug
                case .mechanism(let rig):
                    payload["mechanism"] = rig.id
                case .pdb(let pdbId, let allPdbs, let title):
                    payload["pdb"] = pdbId.uppercased()
                    payload["pdbs"] = allPdbs
                    payload["title"] = title
                case .pocketLab(let pdbId, let title, _, _):
                    payload["pdb"] = pdbId.uppercased()
                    payload["title"] = title
                case .atlasLibrary:
                    payload["mode"] = "atlas"
                    payload["openLibrary"] = true
                case .cinemaLibrary:
                    payload["mode"] = "cinema"
                    payload["openLibrary"] = true
                default:
                    break
                }
                sendMessageToPage(payload)
                applyLandscapeJS()
            } else {
                isPageReady = false
                let req = URLRequest(url: target.embedURL, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 30)
                webView.load(req)
            }
        }

        private func pushTimeIfNeeded(_ seconds: Double, force: Bool) {
            guard isPageReady, loadedHost == .cinema, let ep = player.activeEpisode else { return }
            let now = Date()
            if !force && now.timeIntervalSince(lastSyncTimestamp) < 0.65 { return }
            lastSyncTimestamp = now
            sendMessageToPage([
                "type": "CRPCinemaTime",
                "driveId": ep.driveId,
                "currentTime": seconds,
                "duration": player.clock.duration,
                "paused": !player.isPlaying
            ])
        }

        private func sendMessageToPage(_ dict: [String: Any]) {
            guard let webView,
                  let data = try? JSONSerialization.data(withJSONObject: dict),
                  let jsonStr = String(data: data, encoding: .utf8) else { return }
            let js = "if (window.__resonanceReceiveMessage) { window.__resonanceReceiveMessage(\(jsonStr)); } else { window.postMessage(\(jsonStr), '*'); }"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if let host = navigationAction.request.url?.host?.lowercased(),
               host.contains("googletagmanager.com") || host.contains("google-analytics.com") {
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            applyLandscapeJS()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self else { return }
                self.applyLandscapeJS()
                if !self.isPageReady {
                    self.isPageReady = true
                    self.onReady()
                    self.pushTimeIfNeeded(self.player.clock.currentTime, force: true)
                }
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }

            switch type {
            case "CRPCinemaReady":
                isPageReady = true
                onReady()
                applyLandscapeJS()
                pushTimeIfNeeded(player.clock.currentTime, force: true)

            case "CRPPocketTelemetry":
                // Legacy web ping fires every 140 ms at rest when docked stericClash > 0.45.
                // Continuous CoreHaptics is driven exclusively by CRPPocketForceStream instead.
                break

            case "CRPPocketForceStream":
                PocketHapticForceEngine.shared.handleForceStream(body)

            case "CRPCinemaSelected":
                if let pocket = body["pocket"] as? String, !pocket.isEmpty,
                   let u = URL(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/pocket-lab/?pdb=\(pocket.uppercased())") {
                    onSelectedURLChange(u, "🧲 Pocket Lab · \(pocket.uppercased())")
                } else if let mech = body["mechanism"] as? String, !mech.isEmpty,
                   let u = URL(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/mechanism-lab/?m=\(mech)") {
                    onSelectedURLChange(u, body["title"] as? String)
                } else if let slug = body["slug"] as? String, !slug.isEmpty,
                          let enc = slug.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                          let u = URL(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/?slug=\(enc)") {
                    onSelectedURLChange(u, body["title"] as? String)
                } else if let pdb = body["pdb"] as? String, !pdb.isEmpty,
                          let u = URL(string: "https://yorekms.github.io/deep-dive-podcasts/hub/cinema/?pdb=\(pdb.uppercased())") {
                    onSelectedURLChange(u, "PDB \(pdb.uppercased())")
                }

            case "CRPCinemaSeek":
                guard let time = (body["time"] as? NSNumber)?.doubleValue, time.isFinite else { return }
                let msgDriveId = (body["driveId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let msgEp = (body["ep"] as? NSNumber)?.intValue
                onSeekAudio(msgDriveId, msgEp, max(0, time))

            default:
                break
            }
        }
    }
}

// MARK: - Compact Pinned Audio Transport Bar (Isolated PlaybackClock Observer)

private struct MolecularSheetAudioBar: View {
    @ObservedObject var player: AudioPlayerEngine
    @ObservedObject var clock: PlaybackClock
    let episode: PodcastEpisode

    var body: some View {
        let accent = Color(hex: episode.accentHex)
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(episode.splitTitle.headline)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("\(TimeFormatter.clock(clock.currentTime)) / \(TimeFormatter.clock(clock.duration))")
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(ResonancePalette.cyan)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                Haptics.light()
                player.skip(by: -Double(player.skipBackwardSeconds))
            } label: {
                Image(systemName: SkipSymbol.backward(player.skipBackwardSeconds))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)

            Button {
                Haptics.medium()
                player.togglePlayPause()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 15, weight: .black))
                    .foregroundStyle(.black)
                    .frame(width: 38, height: 38)
                    .background(accent)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)

            Button {
                Haptics.light()
                player.skip(by: Double(player.skipForwardSeconds))
            } label: {
                Image(systemName: SkipSymbol.forward(player.skipForwardSeconds))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(ResonancePalette.card)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
        }
    }
}

// MARK: - Extracted Fast-Compiling Subviews for MolecularViewerSheet

private struct MolecularSwitcherChipButton: View {
    let title: String
    let active: Bool
    let activeColor: Color
    var activeForeground: Color = .black
    let borderColor: Color
    let action: () -> Void

    var body: some View {
        let bg: Color = active ? activeColor : ResonancePalette.background
        let fg: Color = active ? activeForeground : .white
        let stroke: Color = active ? activeColor : borderColor
        Button(action: action) {
            Text(title)
                .font(.caption2.weight(.heavy))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(bg)
                .foregroundStyle(fg)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

private struct MolecularSwitcherChipsView: View {
    let currentTarget: MolecularViewerTarget
    let contextEpisode: PodcastEpisode?
    let episodeActionFilms: [ActionCinemaFilm]
    let episodePowersZooms: [PowersOfTenEpisode]
    let episodeMechanism: MechanismLabRig?
    let episodeHeroes: [MolecularCinemaHero]
    @ObservedObject var catalog: CatalogService
    let onSelect: (MolecularViewerTarget) -> Void

    private static let roseAccent = Color(hex: "#F43F5E")

    var body: some View {
        episodeSpecificChips
        catalogPortalChips
    }

    @ViewBuilder
    private var episodeSpecificChips: some View {
        ForEach(episodeActionFilms) { film in
            MolecularSwitcherChipButton(
                title: "🎬 \(film.compactChipTitle)",
                active: isActionActive(film.id),
                activeColor: Self.roseAccent,
                activeForeground: .white,
                borderColor: Self.roseAccent.opacity(0.6)
            ) {
                onSelect(MolecularViewerTarget(kind: .actionFilm(film), driveId: contextEpisode?.driveId, epNumber: contextEpisode?.epNumber))
            }
        }

        ForEach(episodePowersZooms) { pot in
            MolecularSwitcherChipButton(
                title: "🔭 \(pot.organ)",
                active: isPowersActive(pot.id),
                activeColor: ResonancePalette.purple,
                activeForeground: .white,
                borderColor: ResonancePalette.purple.opacity(0.6)
            ) {
                onSelect(MolecularViewerTarget(kind: .powersOfTen(pot), driveId: contextEpisode?.driveId, epNumber: contextEpisode?.epNumber))
            }
        }

        if let rig = episodeMechanism {
            MolecularSwitcherChipButton(
                title: "🧪 \(rig.shortName)",
                active: isMechanismActive(rig.id),
                activeColor: ResonancePalette.amber,
                borderColor: ResonancePalette.amber.opacity(0.6)
            ) {
                onSelect(MolecularViewerTarget(kind: .mechanism(rig), driveId: contextEpisode?.driveId, epNumber: contextEpisode?.epNumber))
            }
        }

        ForEach(episodeHeroes) { hero in
            let lbl = "\(hero.isShowcase ? "🧱" : "⚛️") \(hero.shortLabel)"
            MolecularSwitcherChipButton(
                title: lbl,
                active: isHeroActive(hero.slug),
                activeColor: ResonancePalette.cyan,
                borderColor: ResonancePalette.cyan.opacity(0.55)
            ) {
                onSelect(MolecularViewerTarget(
                    kind: .hero(slug: hero.slug, label: hero.shortLabel, isShowcase: hero.isShowcase),
                    driveId: contextEpisode?.driveId ?? hero.driveId,
                    epNumber: contextEpisode?.epNumber ?? hero.ep
                ))
            }
        }

        if let ep = contextEpisode {
            ForEach(ep.pdbs.prefix(6)) { pdb in
                let pid = pdb.id.uppercased()
                let hasMem = catalog.hasBilayer(pdbId: pid)
                MolecularSwitcherChipButton(
                    title: "\(hasMem ? "🧱" : "🧬") \(pid)",
                    active: isPdbActive(pid),
                    activeColor: ResonancePalette.emerald,
                    borderColor: ResonancePalette.emerald.opacity(0.5)
                ) {
                    onSelect(MolecularViewerTarget(
                        kind: .pdb(id: pid, allPdbs: ep.pdbs.map(\.id), title: ep.splitTitle.headline),
                        driveId: ep.driveId,
                        epNumber: ep.epNumber
                    ))
                }
            }
        }
    }

    @ViewBuilder
    private var catalogPortalChips: some View {
        let pocketPdb = contextEpisode.flatMap { catalog.primaryPdbId(for: $0) } ?? "8EF5"
        MolecularSwitcherChipButton(
            title: "🧲 Feel Forces",
            active: currentTarget.isPocketLab,
            activeColor: ResonancePalette.amber,
            borderColor: ResonancePalette.amber.opacity(0.6)
        ) {
            onSelect(MolecularViewerTarget(
                kind: .pocketLab(pdbId: pocketPdb, title: contextEpisode?.splitTitle.headline ?? "PDB \(pocketPdb)", pH: nil, viscosityCp: nil),
                driveId: contextEpisode?.driveId,
                epNumber: contextEpisode?.epNumber
            ))
        }

        MolecularSwitcherChipButton(
            title: "🎬 \(max(100, catalog.actionFilms.count)) Films",
            active: isVideoCatalogActive(.action),
            activeColor: Self.roseAccent,
            activeForeground: .white,
            borderColor: Self.roseAccent.opacity(0.45)
        ) {
            onSelect(MolecularViewerTarget(kind: .videoCatalog(tab: .action), driveId: contextEpisode?.driveId, epNumber: contextEpisode?.epNumber))
        }

        MolecularSwitcherChipButton(
            title: "🔭 \(max(87, catalog.powersOfTenEpisodes.count)) Zooms",
            active: isVideoCatalogActive(.powers),
            activeColor: ResonancePalette.purple,
            activeForeground: .white,
            borderColor: ResonancePalette.purple.opacity(0.45)
        ) {
            onSelect(MolecularViewerTarget(kind: .videoCatalog(tab: .powers), driveId: contextEpisode?.driveId, epNumber: contextEpisode?.epNumber))
        }

        MolecularSwitcherChipButton(
            title: "✨ Studio",
            active: currentTarget.isStudio,
            activeColor: ResonancePalette.cyan,
            borderColor: ResonancePalette.cyan.opacity(0.42)
        ) {
            onSelect(MolecularViewerTarget(kind: .studio(tab: nil, m: nil), driveId: contextEpisode?.driveId, epNumber: contextEpisode?.epNumber))
        }

        MolecularSwitcherChipButton(
            title: "📖 1,604 Atlas",
            active: isAtlasActive,
            activeColor: ResonancePalette.emerald,
            borderColor: ResonancePalette.emerald.opacity(0.42)
        ) {
            onSelect(MolecularViewerTarget(kind: .atlasLibrary, driveId: contextEpisode?.driveId, epNumber: contextEpisode?.epNumber))
        }

        MolecularSwitcherChipButton(
            title: "🌌 \(max(168, catalog.cinemaHeroes.count)) 3D",
            active: isCinemaLibraryActive,
            activeColor: ResonancePalette.cyan,
            borderColor: Color.white.opacity(0.18)
        ) {
            onSelect(MolecularViewerTarget(kind: .cinemaLibrary, driveId: contextEpisode?.driveId, epNumber: contextEpisode?.epNumber))
        }
    }

    private func isActionActive(_ id: String) -> Bool {
        if case .actionFilm(let cur) = currentTarget.kind { return cur.id == id }
        return false
    }

    private func isPowersActive(_ id: String) -> Bool {
        if case .powersOfTen(let cur) = currentTarget.kind { return cur.id == id }
        return false
    }

    private func isMechanismActive(_ id: String) -> Bool {
        if case .mechanism(let cur) = currentTarget.kind { return cur.id == id }
        return false
    }

    private func isHeroActive(_ slug: String) -> Bool {
        if case .hero(let cur, _, _) = currentTarget.kind { return cur == slug }
        return false
    }

    private func isPdbActive(_ pid: String) -> Bool {
        if case .pdb(let cur, _, _) = currentTarget.kind { return cur.uppercased() == pid }
        return false
    }

    private func isVideoCatalogActive(_ tab: VideoCatalogTab) -> Bool {
        if case .videoCatalog(let cur) = currentTarget.kind { return cur == tab }
        return false
    }

    private var isAtlasActive: Bool {
        if case .atlasLibrary = currentTarget.kind { return true }
        return false
    }

    private var isCinemaLibraryActive: Bool {
        if case .cinemaLibrary = currentTarget.kind { return true }
        return false
    }
}

private struct LandscapeTopFloatingPill: View {
    let isExpanded: Bool
    let isNativeVideo: Bool
    let isWebCinemaHost: Bool
    let showWebTools: Bool
    @ObservedObject var videoCtrl: MolecularVideoController
    @ObservedObject var player: AudioPlayerEngine
    let onDismiss: () -> Void
    let onPortrait: () -> Void
    let onToggleLibrary: () -> Void
    let onToggleTools: () -> Void
    let onOpenDrawer: () -> Void
    let onCollapse: () -> Void
    let onExpand: () -> Void
    let onActivity: () -> Void

    private static let roseAccent = Color(hex: "#F43F5E")
    private static let roseLight = Color(hex: "#FDA4AF")

    var body: some View {
        if isExpanded {
            expandedBar
        } else {
            collapsedTab
        }
    }

    private var expandedBar: some View {
        HStack(spacing: 8) {
            leadingNavButtons
            Rectangle()
                .fill(Color.white.opacity(0.16))
                .frame(width: 1, height: 18)
            if isNativeVideo {
                videoActionButtons
            } else {
                webActionButtons
            }
            trailingMetaButtons
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial)
        .background(Color.black.opacity(0.42))
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 10, y: 3)
        .padding(.top, 6)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    @ViewBuilder
    private var leadingNavButtons: some View {
        Button {
            Haptics.selection()
            onDismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Color.white.opacity(0.14))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close Viewer")

        Button {
            Haptics.light()
            onPortrait()
        } label: {
            Image(systemName: "arrow.down.right.and.arrow.up.left")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(ResonancePalette.cyan)
                .frame(width: 28, height: 28)
                .background(ResonancePalette.cyan.opacity(0.18))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Return to Portrait")
    }

    @ViewBuilder
    private var videoActionButtons: some View {
        let muted = videoCtrl.isVideoMuted
        let audioBg: Color = muted ? Self.roseAccent.opacity(0.28) : ResonancePalette.emerald.opacity(0.28)
        let audioFg: Color = muted ? Self.roseLight : ResonancePalette.emerald
        Button {
            Haptics.medium()
            videoCtrl.toggleFilmAudio()
            onActivity()
        } label: {
            Label(muted ? "Film VO" : "Podcast", systemImage: muted ? "speaker.wave.2.fill" : "headphones")
                .font(.caption2.weight(.heavy))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(audioBg)
                .foregroundStyle(audioFg)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)

        let ccOn = videoCtrl.captionsEnabled
        let ccBg: Color = ccOn ? ResonancePalette.cyan.opacity(0.26) : Color.white.opacity(0.10)
        let ccFg: Color = ccOn ? ResonancePalette.cyan : Color.white.opacity(0.75)
        Button {
            Haptics.selection()
            videoCtrl.captionsEnabled.toggle()
            onActivity()
        } label: {
            Text("CC")
                .font(.caption2.weight(.heavy))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(ccBg)
                .foregroundStyle(ccFg)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var webActionButtons: some View {
        if let ep = player.activeEpisode {
            Button {
                Haptics.medium()
                player.togglePlayPause()
                onActivity()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 11, weight: .black))
                    .foregroundStyle(.black)
                    .frame(width: 28, height: 28)
                    .background(Color(hex: ep.accentHex))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? "Pause Podcast" : "Play Podcast")
        }

        if isWebCinemaHost {
            Button {
                Haptics.selection()
                onToggleLibrary()
            } label: {
                Label("Library", systemImage: "books.vertical")
                    .font(.caption2.weight(.heavy))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.12))
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }

        let toolsBg: Color = showWebTools ? ResonancePalette.cyan : Color.white.opacity(0.12)
        let toolsFg: Color = showWebTools ? .black : .white
        Button {
            Haptics.selection()
            onToggleTools()
        } label: {
            Label(showWebTools ? "Hide Tools" : "Tools", systemImage: "slider.horizontal.3")
                .font(.caption2.weight(.heavy))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(toolsBg)
                .foregroundStyle(toolsFg)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var trailingMetaButtons: some View {
        Button {
            Haptics.selection()
            onOpenDrawer()
        } label: {
            Image(systemName: "info.circle")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Color.white.opacity(0.12))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open Details & Switcher")

        Button {
            Haptics.light()
            onCollapse()
        } label: {
            Image(systemName: "chevron.up")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white.opacity(0.72))
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Minimize Controls")
    }

    private var collapsedTab: some View {
        Button {
            Haptics.light()
            onExpand()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                Text("Controls")
                    .font(.system(size: 10, weight: .bold))
            }
            .foregroundStyle(.white.opacity(0.82))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color.black.opacity(0.45))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
        .transition(.opacity)
    }
}

private struct LandscapeSlideOverDrawer: View {
    let title: String
    let statusBadge: (text: String, color: Color)?
    let drawerWidth: CGFloat
    let currentTarget: MolecularViewerTarget
    let contextEpisode: PodcastEpisode?
    let episodeActionFilms: [ActionCinemaFilm]
    let episodePowersZooms: [PowersOfTenEpisode]
    let episodeMechanism: MechanismLabRig?
    let episodeHeroes: [MolecularCinemaHero]
    let activeVideoMediaItem: NativeVideoMediaItem?
    @ObservedObject var videoCtrl: MolecularVideoController
    @ObservedObject var catalog: CatalogService
    @ObservedObject var player: AudioPlayerEngine
    let onOpenSafari: () -> Void
    let onClose: () -> Void
    let onSwitchTarget: (MolecularViewerTarget) -> Void
    let onSeekPodcast: (Double) -> Void

    var body: some View {
        ZStack(alignment: .trailing) {
            Color.black.opacity(0.48)
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)

            VStack(spacing: 0) {
                drawerHeader
                drawerBody
                if let playingEp = player.activeEpisode {
                    MolecularSheetAudioBar(player: player, clock: player.clock, episode: playingEp)
                }
            }
            .frame(width: drawerWidth)
            .frame(maxHeight: .infinity)
            .background(Color(red: 0.035, green: 0.055, blue: 0.102).opacity(0.96))
            .overlay(alignment: .leading) {
                Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1)
            }
            .transition(.move(edge: .trailing))
        }
    }

    private var drawerHeader: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let badge = statusBadge {
                    Text(badge.text)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(badge.color)
                }
            }
            Spacer(minLength: 4)
            Button {
                Haptics.light()
                onOpenSafari()
            } label: {
                Image(systemName: "safari")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ResonancePalette.cyan)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)

            Button {
                Haptics.selection()
                onClose()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(ResonancePalette.card)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1)
        }
    }

    private var drawerBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("SWITCH SIMULATION OR 3D STAGE")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(ResonancePalette.cyan)
                    FlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                        MolecularSwitcherChipsView(
                            currentTarget: currentTarget,
                            contextEpisode: contextEpisode,
                            episodeActionFilms: episodeActionFilms,
                            episodePowersZooms: episodePowersZooms,
                            episodeMechanism: episodeMechanism,
                            episodeHeroes: episodeHeroes,
                            catalog: catalog,
                            onSelect: onSwitchTarget
                        )
                    }
                }

                if let mediaItem = activeVideoMediaItem {
                    Divider().overlay(Color.white.opacity(0.10))
                    NativeVideoCompanionDetails(
                        item: mediaItem,
                        videoCtrl: videoCtrl,
                        catalog: catalog,
                        player: player,
                        isCompactDrawer: true,
                        onRequestLandscape: nil,
                        onSwitchTarget: onSwitchTarget,
                        onSeekPodcast: onSeekPodcast
                    )
                }
            }
            .padding(12)
        }
    }
}

// MARK: - Interactive 1080p Molecular Video & 3D Stage Sheet

struct MolecularViewerSheet: View {
    let initialTarget: MolecularViewerTarget
    @ObservedObject var catalog: CatalogService
    @ObservedObject var player: AudioPlayerEngine
    let onOpenInSafari: (URL) -> Void
    let onDismiss: () -> Void

    @StateObject private var videoCtrl = MolecularVideoController()
    @State private var currentTarget: MolecularViewerTarget
    @State private var activeStandaloneURL: URL
    @State private var activeSubtitle: String?
    @State private var isViewerLoaded: Bool = false

    // Responsive Full-Widescreen Landscape Theater State
    @State private var viewportSize: CGSize = CGSize(width: 393, height: 852)
    @State private var landscapeHUDExpanded: Bool = true
    @State private var showLandscapeDrawer: Bool = false
    @State private var showLandscapeWebTools: Bool = false
    @State private var libraryToggleTrigger: Int = 0
    @State private var didForceLandscape: Bool = false
    @State private var hudAutoHideTask: Task<Void, Never>?

    private static let roseAccent = Color(hex: "#F43F5E")

    init(
        initialTarget: MolecularViewerTarget,
        catalog: CatalogService,
        player: AudioPlayerEngine,
        onOpenInSafari: @escaping (URL) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.initialTarget = initialTarget
        self.catalog = catalog
        self.player = player
        self.onOpenInSafari = onOpenInSafari
        self.onDismiss = onDismiss
        _currentTarget = State(initialValue: initialTarget)
        _activeStandaloneURL = State(initialValue: initialTarget.standaloneURL)
    }

    private var isLandscape: Bool {
        viewportSize.width > viewportSize.height
    }

    private var isTheaterLandscape: Bool {
        isLandscape && !currentTarget.isVideoCatalog
    }

    private var isWebCinemaHost: Bool {
        !currentTarget.isNativeVideo
            && !currentTarget.isVideoCatalog
            && !currentTarget.isMechanism
            && !currentTarget.isStudio
            && !currentTarget.isPocketLab
    }

    private var activeVideoMediaItem: NativeVideoMediaItem? {
        switch currentTarget.kind {
        case .actionFilm(let film): return .action(film)
        case .powersOfTen(let pot): return .powers(pot)
        default: return nil
        }
    }

    private var contextEpisode: PodcastEpisode? {
        if let did = currentTarget.driveId, let ep = catalog.episodes.first(where: { $0.driveId == did }) {
            return ep
        }
        return player.activeEpisode
    }

    private var episodeActionFilms: [ActionCinemaFilm] {
        guard let ep = contextEpisode else { return [] }
        return catalog.actionFilms(for: ep)
    }

    private var episodePowersZooms: [PowersOfTenEpisode] {
        guard let ep = contextEpisode else { return [] }
        return catalog.powersOfTen(for: ep)
    }

    private var episodeHeroes: [MolecularCinemaHero] {
        guard let ep = contextEpisode else { return [] }
        let direct = catalog.cinemaHeroes(for: ep)
        return direct.isEmpty ? catalog.relatedCinemaHeroes(for: ep) : direct
    }

    private var episodeMechanism: MechanismLabRig? {
        guard let ep = contextEpisode else { return nil }
        return catalog.mechanismRig(for: ep)
    }

    private var statusBadge: (text: String, color: Color)? {
        switch currentTarget.kind {
        case .actionFilm:
            return ("● 1080p Action Film", Self.roseAccent)
        case .powersOfTen(let pot):
            return ("● \(pot.span) · 1080p", ResonancePalette.purple)
        case .studio:
            return ("● Unified Studio", ResonancePalette.cyan)
        case .pocketLab:
            return ("● Haptic Pocket · pH & η", ResonancePalette.amber)
        case .mechanism(let rig):
            if player.activeEpisode?.epNumber == rig.ep {
                return ("● 36f Live Mechanism", ResonancePalette.amber)
            }
            return nil
        case .hero(let slug, _, _):
            if let ep = player.activeEpisode, catalog.cinemaHeroes(for: ep).contains(where: { $0.slug == slug }) {
                return ("● Audio Synced", ResonancePalette.emerald)
            }
            return nil
        default:
            return nil
        }
    }

    var body: some View {
        NavigationStack {
            mainStageZStack
                .overlay(alignment: .top) {
                    if isTheaterLandscape && !showLandscapeDrawer {
                        floatingPillView
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(isTheaterLandscape ? .hidden : .visible, for: .navigationBar)
                .toolbar {
                    portraitToolbarContent
                }
        }
        .background {
            viewportSizeReader
        }
        .statusBarHidden(isTheaterLandscape)
        .persistentSystemOverlays(isTheaterLandscape ? .hidden : .automatic)
        .preferredColorScheme(.dark)
        .onChange(of: isLandscape) { _, nowLandscape in
            handleOrientationChange(nowLandscape)
        }
        .onChange(of: currentTarget.isVideoCatalog) { _, isCatalog in
            if isLandscape && !isCatalog {
                landscapeHUDExpanded = true
                scheduleLandscapeHUDAutoCollapse()
            }
        }
        .onDisappear {
            PocketHapticForceEngine.shared.stop()
            hudAutoHideTask?.cancel()
            hudAutoHideTask = nil
        }
    }

    private var mainStageZStack: some View {
        let rootBg: Color = isTheaterLandscape ? .black : Color(red: 0.024, green: 0.039, blue: 0.078)
        let ignoredEdges: Edge.Set = isTheaterLandscape ? .all : []
        return ZStack {
            rootBg.ignoresSafeArea()

            VStack(spacing: 0) {
                if !isTheaterLandscape {
                    portraitSwitcherStrip
                }

                activeStageContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if !isLandscape, let playingEp = player.activeEpisode {
                    MolecularSheetAudioBar(player: player, clock: player.clock, episode: playingEp)
                }
            }
            .ignoresSafeArea(.all, edges: ignoredEdges)

            if isTheaterLandscape && showLandscapeDrawer {
                slideOverDrawerView
            }
        }
    }

    private var portraitSwitcherStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                MolecularSwitcherChipsView(
                    currentTarget: currentTarget,
                    contextEpisode: contextEpisode,
                    episodeActionFilms: episodeActionFilms,
                    episodePowersZooms: episodePowersZooms,
                    episodeMechanism: episodeMechanism,
                    episodeHeroes: episodeHeroes,
                    catalog: catalog,
                    onSelect: { switchTo($0) }
                )
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(ResonancePalette.card)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
        }
    }

    @ViewBuilder
    private var activeStageContent: some View {
        switch currentTarget.kind {
        case .actionFilm(let film):
            NativeMolecularVideoStage(
                item: .action(film),
                videoCtrl: videoCtrl,
                catalog: catalog,
                player: player,
                isLandscape: isTheaterLandscape,
                containerWidth: viewportSize.width,
                onRequestLandscape: { requestLandscapeWidescreen() },
                onSwitchTarget: { switchTo($0) },
                onSeekPodcast: { seekPodcastAndPlay($0) }
            )
        case .powersOfTen(let pot):
            NativeMolecularVideoStage(
                item: .powers(pot),
                videoCtrl: videoCtrl,
                catalog: catalog,
                player: player,
                isLandscape: isTheaterLandscape,
                containerWidth: viewportSize.width,
                onRequestLandscape: { requestLandscapeWidescreen() },
                onSwitchTarget: { switchTo($0) },
                onSeekPodcast: { seekPodcastAndPlay($0) }
            )
        case .videoCatalog(let initialTab):
            MolecularVideoCatalogView(
                initialTab: initialTab,
                isLandscape: isLandscape,
                catalog: catalog,
                onSelectActionFilm: { film in
                    switchTo(MolecularViewerTarget(kind: .actionFilm(film), driveId: contextEpisode?.driveId, epNumber: contextEpisode?.epNumber))
                },
                onSelectPowersEpisode: { pot in
                    switchTo(MolecularViewerTarget(kind: .powersOfTen(pot), driveId: contextEpisode?.driveId, epNumber: contextEpisode?.epNumber))
                }
            )
        default:
            webStageContent
        }
    }

    private var webStageContent: some View {
        let stageBg: Color = isTheaterLandscape
            ? Color(red: 0.012, green: 0.027, blue: 0.063)
            : Color(red: 0.024, green: 0.039, blue: 0.078)
        return ZStack {
            stageBg
            MolecularWebView(
                target: currentTarget,
                player: player,
                isLandscapeTheater: isTheaterLandscape,
                showLandscapeControls: showLandscapeWebTools,
                libraryToggleTrigger: libraryToggleTrigger,
                onReady: { isViewerLoaded = true },
                onSelectedURLChange: { newURL, newTitle in
                    activeStandaloneURL = newURL
                    if let newTitle, !newTitle.isEmpty {
                        activeSubtitle = newTitle
                    }
                },
                onSeekAudio: { driveId, epNum, sec in
                    handleWebAudioSeek(driveId: driveId, epNumber: epNum, seconds: sec)
                }
            )

            if !isViewerLoaded {
                VStack(spacing: 10) {
                    ProgressView()
                        .tint(ResonancePalette.cyan)
                    Text("Loading Live 3D Molecular Stage…")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white.opacity(0.85))
                }
                .padding(16)
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    private var floatingPillView: some View {
        LandscapeTopFloatingPill(
            isExpanded: landscapeHUDExpanded,
            isNativeVideo: currentTarget.isNativeVideo,
            isWebCinemaHost: isWebCinemaHost,
            showWebTools: showLandscapeWebTools,
            videoCtrl: videoCtrl,
            player: player,
            onDismiss: { dismissViewer() },
            onPortrait: { requestPortraitView() },
            onToggleLibrary: {
                libraryToggleTrigger += 1
                scheduleLandscapeHUDAutoCollapse()
            },
            onToggleTools: {
                showLandscapeWebTools.toggle()
                if showLandscapeWebTools {
                    hudAutoHideTask?.cancel()
                } else {
                    scheduleLandscapeHUDAutoCollapse()
                }
            },
            onOpenDrawer: {
                hudAutoHideTask?.cancel()
                withAnimation(.easeInOut(duration: 0.2)) {
                    showLandscapeDrawer = true
                }
            },
            onCollapse: {
                hudAutoHideTask?.cancel()
                withAnimation(.easeInOut(duration: 0.2)) {
                    landscapeHUDExpanded = false
                }
            },
            onExpand: {
                withAnimation(.easeInOut(duration: 0.2)) {
                    landscapeHUDExpanded = true
                }
                scheduleLandscapeHUDAutoCollapse()
            },
            onActivity: { scheduleLandscapeHUDAutoCollapse() }
        )
    }

    private var slideOverDrawerView: some View {
        LandscapeSlideOverDrawer(
            title: activeSubtitle ?? currentTarget.displayTitle,
            statusBadge: statusBadge,
            drawerWidth: min(350, max(280, viewportSize.width * 0.44)),
            currentTarget: currentTarget,
            contextEpisode: contextEpisode,
            episodeActionFilms: episodeActionFilms,
            episodePowersZooms: episodePowersZooms,
            episodeMechanism: episodeMechanism,
            episodeHeroes: episodeHeroes,
            activeVideoMediaItem: activeVideoMediaItem,
            videoCtrl: videoCtrl,
            catalog: catalog,
            player: player,
            onOpenSafari: { openInSafari() },
            onClose: {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showLandscapeDrawer = false
                }
                scheduleLandscapeHUDAutoCollapse()
            },
            onSwitchTarget: { target in
                switchTo(target)
                withAnimation(.easeInOut(duration: 0.2)) {
                    showLandscapeDrawer = false
                }
                scheduleLandscapeHUDAutoCollapse()
            },
            onSeekPodcast: { seekPodcastAndPlay($0) }
        )
    }

    @ToolbarContentBuilder
    private var portraitToolbarContent: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            VStack(spacing: 1) {
                Text(activeSubtitle ?? currentTarget.displayTitle)
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let badge = statusBadge {
                    Text(badge.text)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(badge.color)
                }
            }
        }
        ToolbarItemGroup(placement: .topBarLeading) {
            Button {
                Haptics.light()
                openInSafari()
            } label: {
                Image(systemName: "safari")
                    .foregroundStyle(ResonancePalette.cyan)
            }
            .accessibilityLabel("Open Full Page in Browser")

            if !currentTarget.isVideoCatalog && !isLandscape {
                Button {
                    Haptics.medium()
                    requestLandscapeWidescreen()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ResonancePalette.cyan)
                }
                .accessibilityLabel("Expand to Widescreen Landscape")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("Done") {
                Haptics.selection()
                dismissViewer()
            }
            .font(.subheadline.weight(.bold))
            .foregroundStyle(ResonancePalette.cyan)
        }
    }

    private var viewportSizeReader: some View {
        GeometryReader { geo in
            Color.clear
                .onAppear {
                    let initial = geo.size.width > 0 && geo.size.height > 0
                        ? geo.size
                        : ScreenOrientationHelper.currentBoundsSize
                    viewportSize = initial
                }
                .onChange(of: geo.size) { _, newSize in
                    if newSize.width > 0 && newSize.height > 0 {
                        viewportSize = newSize
                    }
                }
        }
        .ignoresSafeArea()
    }

    // MARK: - Helpers

    private func handleOrientationChange(_ nowLandscape: Bool) {
        if nowLandscape {
            showLandscapeDrawer = false
            showLandscapeWebTools = false
            landscapeHUDExpanded = true
            scheduleLandscapeHUDAutoCollapse()
        } else {
            hudAutoHideTask?.cancel()
            hudAutoHideTask = nil
            showLandscapeDrawer = false
            showLandscapeWebTools = false
            didForceLandscape = false
        }
    }

    private func requestLandscapeWidescreen() {
        didForceLandscape = true
        ScreenOrientationHelper.request(.landscapeRight)
    }

    private func requestPortraitView() {
        didForceLandscape = false
        ScreenOrientationHelper.request(.portrait)
    }

    private func dismissViewer() {
        hudAutoHideTask?.cancel()
        hudAutoHideTask = nil
        videoCtrl.stopAndRelease()
        if didForceLandscape {
            didForceLandscape = false
            ScreenOrientationHelper.request(.portrait)
        }
        onDismiss()
    }

    private func openInSafari() {
        hudAutoHideTask?.cancel()
        hudAutoHideTask = nil
        videoCtrl.stopAndRelease()
        if didForceLandscape {
            didForceLandscape = false
            ScreenOrientationHelper.request(.portrait)
        }
        onOpenInSafari(activeStandaloneURL)
    }

    private func seekPodcastAndPlay(_ seconds: Double) {
        Haptics.light()
        player.seek(to: seconds)
        if !player.isPlaying { player.play() }
    }

    private func handleWebAudioSeek(driveId: String?, epNumber: Int?, seconds: Double) {
        let cleanDrive = (driveId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let activeDrive = player.activeEpisode?.driveId ?? ""
        let activeEp = player.activeEpisode?.epNumber ?? 0
        let sameDrive = cleanDrive.isEmpty || cleanDrive == activeDrive
        let sameEp = (epNumber ?? 0) == 0 || (activeEp > 0 && epNumber == activeEp)
        if sameDrive && sameEp {
            seekPodcastAndPlay(seconds)
            return
        }
        if !cleanDrive.isEmpty, let matched = catalog.episode(forDriveId: cleanDrive) {
            Haptics.medium()
            player.loadEpisode(matched, autoPlay: true, startAtSeconds: max(0, seconds))
            return
        }
        if let epNumber, epNumber > 0, let matched = catalog.episode(forNumber: epNumber) {
            Haptics.medium()
            player.loadEpisode(matched, autoPlay: true, startAtSeconds: max(0, seconds))
            return
        }
        seekPodcastAndPlay(seconds)
    }

    private func scheduleLandscapeHUDAutoCollapse() {
        hudAutoHideTask?.cancel()
        guard isTheaterLandscape && !showLandscapeDrawer && !showLandscapeWebTools else { return }
        hudAutoHideTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if isTheaterLandscape && !showLandscapeDrawer && !showLandscapeWebTools {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        landscapeHUDExpanded = false
                    }
                }
            }
        }
    }

    private func switchTo(_ target: MolecularViewerTarget) {
        Haptics.selection()
        if !target.isNativeVideo {
            videoCtrl.stopAndRelease()
        }
        if !target.isNativeVideo && !target.isVideoCatalog {
            let prevWasWeb = !currentTarget.isNativeVideo && !currentTarget.isVideoCatalog
            if !prevWasWeb
                || target.isMechanism != currentTarget.isMechanism
                || target.isStudio != currentTarget.isStudio
                || target.isPocketLab != currentTarget.isPocketLab {
                isViewerLoaded = false
            }
        }
        if target.isNativeVideo || target.isVideoCatalog {
            showLandscapeWebTools = false
        }
        currentTarget = target
        activeStandaloneURL = target.standaloneURL
        activeSubtitle = nil
        if isLandscape && !target.isVideoCatalog {
            showLandscapeDrawer = false
            landscapeHUDExpanded = true
            scheduleLandscapeHUDAutoCollapse()
        }
    }
}
