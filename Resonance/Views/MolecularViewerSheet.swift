import AVFoundation
import AVKit
import Combine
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

// MARK: - Native AVPlayerViewController with Fullscreen-Preserved Science Captions

private struct NativeAVVideoView: UIViewControllerRepresentable {
    let avPlayer: AVPlayer
    let captionText: String?

    final class Coordinator {
        let captionPill = UIView()
        let captionLabel = UILabel()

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
            NSLayoutConstraint.activate([
                captionPill.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
                captionPill.leadingAnchor.constraint(greaterThanOrEqualTo: overlay.safeAreaLayoutGuide.leadingAnchor, constant: 14),
                captionPill.trailingAnchor.constraint(lessThanOrEqualTo: overlay.safeAreaLayoutGuide.trailingAnchor, constant: -14),
                captionPill.bottomAnchor.constraint(equalTo: overlay.safeAreaLayoutGuide.bottomAnchor, constant: -42)
            ])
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
        vc.view.backgroundColor = UIColor(red: 0.024, green: 0.039, blue: 0.078, alpha: 1.0)
        if let overlay = vc.contentOverlayView {
            context.coordinator.install(in: overlay)
        }
        context.coordinator.updateCaption(captionText)
        return vc
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        if uiViewController.player !== avPlayer {
            uiViewController.player = avPlayer
        }
        if let overlay = uiViewController.contentOverlayView {
            context.coordinator.install(in: overlay)
        }
        context.coordinator.updateCaption(captionText)
    }
}

// MARK: - Native 1080p Molecular Video Stage (Action Cinema 100 + Powers of Ten 87)

private struct NativeMolecularVideoStage: View {
    enum MediaItem: Equatable {
        case action(ActionCinemaFilm)
        case powers(PowersOfTenEpisode)
    }

    let item: MediaItem
    @ObservedObject var videoCtrl: MolecularVideoController
    @ObservedObject var catalog: CatalogService
    @ObservedObject var player: AudioPlayerEngine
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

    private var currentPosterURL: URL? {
        actionFilm?.posterURL ?? powersEp?.posterURL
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
        VStack(spacing: 0) {
            // 16:9 Hardware-Accelerated Native 1080p Video Viewport (with Native Fullscreen + Captions)
            ZStack {
                Color(red: 0.02, green: 0.03, blue: 0.07)

                if let poster = currentPosterURL, videoCtrl.isLoading {
                    AsyncImage(url: poster) { phase in
                        if case .success(let img) = phase {
                            img.resizable().scaledToFit().opacity(0.45)
                        }
                    }
                }

                NativeAVVideoView(
                    avPlayer: videoCtrl.avPlayer,
                    captionText: videoCtrl.activeCaption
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
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .background(Color.black)

            // Interactive Video Controls, Cut Selector, Live Synced Shots, Legend & 3D Cross-Jumps
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Audio Coordination & Captions Action Strip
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
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
        }
        .background(Color(red: 0.024, green: 0.039, blue: 0.078))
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
                    }
                }
            }
        }
    }
}

// MARK: - Native Searchable 1080p Cinema Catalog (All 100 Action Films + All 87 Powers-of-Ten Zooms)

private struct MolecularVideoCatalogView: View {
    let initialTab: VideoCatalogTab
    @ObservedObject var catalog: CatalogService
    let onSelectActionFilm: (ActionCinemaFilm) -> Void
    let onSelectPowersEpisode: (PowersOfTenEpisode) -> Void

    @State private var activeTab: VideoCatalogTab
    @State private var selectedSeason: Int = 0 // 0 = All Seasons
    @State private var query: String = ""

    init(
        initialTab: VideoCatalogTab,
        catalog: CatalogService,
        onSelectActionFilm: @escaping (ActionCinemaFilm) -> Void,
        onSelectPowersEpisode: @escaping (PowersOfTenEpisode) -> Void
    ) {
        self.initialTab = initialTab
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

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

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

// MARK: - Native Audio-Synced WKWebView for 168-Model Molecular Cinema, 1,604-PDB Atlas, 100 Mechanism Lab & Studio

private struct MolecularWebView: UIViewRepresentable {
    let target: MolecularViewerTarget
    let player: AudioPlayerEngine
    let onReady: () -> Void
    let onSelectedURLChange: (URL, String?) -> Void
    let onSeekAudio: (Double) -> Void

    private enum WebPageHost: Equatable {
        case cinema, mechanism, studio
    }

    private static func hostKind(for target: MolecularViewerTarget) -> WebPageHost {
        if target.isMechanism { return .mechanism }
        if target.isStudio { return .studio }
        return .cinema
    }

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
        cfg.userContentController = ucc

        let webView = WKWebView(frame: .zero, configuration: cfg)
        let bg = UIColor(red: 0.024, green: 0.039, blue: 0.078, alpha: 1.0) // #060a14
        webView.isOpaque = false
        webView.backgroundColor = bg
        webView.scrollView.backgroundColor = bg
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.navigationDelegate = context.coordinator

        context.coordinator.attach(webView: webView)
        context.coordinator.load(target: target)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onReady = onReady
        context.coordinator.onSelectedURLChange = onSelectedURLChange
        context.coordinator.onSeekAudio = onSeekAudio
        context.coordinator.load(target: target)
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

        var onReady: () -> Void
        var onSelectedURLChange: (URL, String?) -> Void
        var onSeekAudio: (Double) -> Void

        init(
            player: AudioPlayerEngine,
            onReady: @escaping () -> Void,
            onSelectedURLChange: @escaping (URL, String?) -> Void,
            onSeekAudio: @escaping (Double) -> Void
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
            timeCancellable?.cancel()
            timeCancellable = nil
            webView.configuration.userContentController.removeScriptMessageHandler(forName: "resonanceBridge")
            webView.navigationDelegate = nil
            self.webView = nil
        }

        func load(target: MolecularViewerTarget) {
            guard let webView else { return }
            guard target.id != lastLoadedTargetId else { return }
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
            let js = "if (window.__resonanceReceiveMessage) { window.__resonanceReceiveMessage(\(jsonStr)); }"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self else { return }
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
                pushTimeIfNeeded(player.clock.currentTime, force: true)

            case "CRPCinemaSelected":
                if let mech = body["mechanism"] as? String, !mech.isEmpty,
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
                let msgDriveId = (body["driveId"] as? String) ?? ""
                let msgEp = (body["ep"] as? NSNumber)?.intValue ?? 0
                let activeDriveId = player.activeEpisode?.driveId ?? ""
                let activeEp = player.activeEpisode?.epNumber ?? 0
                let okDrive = msgDriveId.isEmpty || msgDriveId == activeDriveId
                let okEp = msgEp == 0 || (activeEp > 0 && msgEp == activeEp)
                if okDrive && okEp {
                    onSeekAudio(max(0, time))
                }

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
            VStack(spacing: 0) {
                // Quick Model & Video Switcher Strip
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        // 1. Episode's 1080p Action Cinema Films
                        ForEach(episodeActionFilms) { film in
                            let isActive: Bool = {
                                if case .actionFilm(let cur) = currentTarget.kind { return cur.id == film.id }
                                return false
                            }()
                            switcherChip(
                                "🎬 \(film.compactChipTitle)",
                                active: isActive,
                                activeColor: Self.roseAccent,
                                activeForeground: .white,
                                borderColor: Self.roseAccent.opacity(0.6)
                            ) {
                                switchTo(MolecularViewerTarget(kind: .actionFilm(film), driveId: contextEpisode?.driveId, epNumber: contextEpisode?.epNumber))
                            }
                        }

                        // 2. Episode's 1080p Powers-of-Ten Zooms
                        ForEach(episodePowersZooms) { pot in
                            let isActive: Bool = {
                                if case .powersOfTen(let cur) = currentTarget.kind { return cur.id == pot.id }
                                return false
                            }()
                            switcherChip(
                                "🔭 \(pot.organ)",
                                active: isActive,
                                activeColor: ResonancePalette.purple,
                                activeForeground: .white,
                                borderColor: ResonancePalette.purple.opacity(0.6)
                            ) {
                                switchTo(MolecularViewerTarget(kind: .powersOfTen(pot), driveId: contextEpisode?.driveId, epNumber: contextEpisode?.epNumber))
                            }
                        }

                        // 3. Episode's Live 36f Mechanism Rig
                        if let rig = episodeMechanism {
                            let isActive: Bool = {
                                if case .mechanism(let cur) = currentTarget.kind { return cur.id == rig.id }
                                return false
                            }()
                            switcherChip(
                                "🧪 \(rig.shortName)",
                                active: isActive,
                                activeColor: ResonancePalette.amber,
                                borderColor: ResonancePalette.amber.opacity(0.6)
                            ) {
                                switchTo(MolecularViewerTarget(kind: .mechanism(rig), driveId: contextEpisode?.driveId, epNumber: contextEpisode?.epNumber))
                            }
                        }

                        // 4. Episode's Molecular Heroes / 80 nm Showcases
                        ForEach(episodeHeroes) { hero in
                            let isActive: Bool = {
                                if case .hero(let slug, _, _) = currentTarget.kind { return slug == hero.slug }
                                return false
                            }()
                            let lbl = "\(hero.isShowcase ? "🧱" : "⚛️") \(hero.shortLabel)"
                            switcherChip(
                                lbl,
                                active: isActive,
                                activeColor: ResonancePalette.cyan,
                                borderColor: ResonancePalette.cyan.opacity(0.55)
                            ) {
                                switchTo(MolecularViewerTarget(
                                    kind: .hero(slug: hero.slug, label: hero.shortLabel, isShowcase: hero.isShowcase),
                                    driveId: contextEpisode?.driveId ?? hero.driveId,
                                    epNumber: contextEpisode?.epNumber ?? hero.ep
                                ))
                            }
                        }

                        // 5. Episode's Verified PDBs
                        if let ep = contextEpisode {
                            ForEach(ep.pdbs.prefix(6)) { pdb in
                                let pid = pdb.id.uppercased()
                                let isActive: Bool = {
                                    if case .pdb(let cur, _, _) = currentTarget.kind { return cur.uppercased() == pid }
                                    return false
                                }()
                                let hasMem = catalog.hasBilayer(pdbId: pid)
                                switcherChip(
                                    "\(hasMem ? "🧱" : "🧬") \(pid)",
                                    active: isActive,
                                    activeColor: ResonancePalette.emerald,
                                    borderColor: ResonancePalette.emerald.opacity(0.5)
                                ) {
                                    switchTo(MolecularViewerTarget(
                                        kind: .pdb(id: pid, allPdbs: ep.pdbs.map(\.id), title: ep.splitTitle.headline),
                                        driveId: ep.driveId,
                                        epNumber: ep.epNumber
                                    ))
                                }
                            }
                        }

                        // 6. Native 100 Action Films Catalog
                        let isActionCatActive: Bool = {
                            if case .videoCatalog(let tab) = currentTarget.kind { return tab == .action }
                            return false
                        }()
                        switcherChip(
                            "🎬 \(max(100, catalog.actionFilms.count)) Films",
                            active: isActionCatActive,
                            activeColor: Self.roseAccent,
                            activeForeground: .white,
                            borderColor: Self.roseAccent.opacity(0.45)
                        ) {
                            switchTo(MolecularViewerTarget(kind: .videoCatalog(tab: .action), driveId: contextEpisode?.driveId, epNumber: contextEpisode?.epNumber))
                        }

                        // 7. Native 87 Powers-of-Ten Catalog
                        let isPowersCatActive: Bool = {
                            if case .videoCatalog(let tab) = currentTarget.kind { return tab == .powers }
                            return false
                        }()
                        switcherChip(
                            "🔭 \(max(87, catalog.powersOfTenEpisodes.count)) Zooms",
                            active: isPowersCatActive,
                            activeColor: ResonancePalette.purple,
                            activeForeground: .white,
                            borderColor: ResonancePalette.purple.opacity(0.45)
                        ) {
                            switchTo(MolecularViewerTarget(kind: .videoCatalog(tab: .powers), driveId: contextEpisode?.driveId, epNumber: contextEpisode?.epNumber))
                        }

                        // 8. Unified Studio Web Portal
                        switcherChip(
                            "✨ Studio",
                            active: currentTarget.isStudio,
                            activeColor: ResonancePalette.cyan,
                            borderColor: ResonancePalette.cyan.opacity(0.42)
                        ) {
                            switchTo(MolecularViewerTarget(kind: .studio(tab: nil, m: nil), driveId: contextEpisode?.driveId, epNumber: contextEpisode?.epNumber))
                        }

                        // 9. 1,604-PDB Auto-Bilayer Atlas
                        let isAtlasActive: Bool = {
                            if case .atlasLibrary = currentTarget.kind { return true }
                            return false
                        }()
                        switcherChip(
                            "📖 1,604 Atlas",
                            active: isAtlasActive,
                            activeColor: ResonancePalette.emerald,
                            borderColor: ResonancePalette.emerald.opacity(0.42)
                        ) {
                            switchTo(MolecularViewerTarget(kind: .atlasLibrary, driveId: contextEpisode?.driveId, epNumber: contextEpisode?.epNumber))
                        }

                        // 10. All 168 3D Molecular Heroes & Showcases
                        let isCinemaActive: Bool = {
                            if case .cinemaLibrary = currentTarget.kind { return true }
                            return false
                        }()
                        switcherChip(
                            "🌌 \(max(168, catalog.cinemaHeroes.count)) 3D",
                            active: isCinemaActive,
                            activeColor: ResonancePalette.cyan,
                            borderColor: Color.white.opacity(0.18)
                        ) {
                            switchTo(MolecularViewerTarget(kind: .cinemaLibrary, driveId: contextEpisode?.driveId, epNumber: contextEpisode?.epNumber))
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .background(ResonancePalette.card)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                }

                // Active Stage: Native 1080p Video, Native Video Catalog, OR Interactive 3D WebGL
                Group {
                    switch currentTarget.kind {
                    case .actionFilm(let film):
                        NativeMolecularVideoStage(
                            item: .action(film),
                            videoCtrl: videoCtrl,
                            catalog: catalog,
                            player: player,
                            onSwitchTarget: { switchTo($0) },
                            onSeekPodcast: { sec in
                                Haptics.light()
                                player.seek(to: sec)
                                if !player.isPlaying { player.play() }
                            }
                        )
                    case .powersOfTen(let pot):
                        NativeMolecularVideoStage(
                            item: .powers(pot),
                            videoCtrl: videoCtrl,
                            catalog: catalog,
                            player: player,
                            onSwitchTarget: { switchTo($0) },
                            onSeekPodcast: { sec in
                                Haptics.light()
                                player.seek(to: sec)
                                if !player.isPlaying { player.play() }
                            }
                        )
                    case .videoCatalog(let initialTab):
                        MolecularVideoCatalogView(
                            initialTab: initialTab,
                            catalog: catalog,
                            onSelectActionFilm: { film in
                                switchTo(MolecularViewerTarget(kind: .actionFilm(film), driveId: contextEpisode?.driveId, epNumber: contextEpisode?.epNumber))
                            },
                            onSelectPowersEpisode: { pot in
                                switchTo(MolecularViewerTarget(kind: .powersOfTen(pot), driveId: contextEpisode?.driveId, epNumber: contextEpisode?.epNumber))
                            }
                        )
                    default:
                        ZStack {
                            Color(red: 0.024, green: 0.039, blue: 0.078)
                            MolecularWebView(
                                target: currentTarget,
                                player: player,
                                onReady: {
                                    isViewerLoaded = true
                                },
                                onSelectedURLChange: { newURL, newTitle in
                                    activeStandaloneURL = newURL
                                    if let newTitle, !newTitle.isEmpty {
                                        activeSubtitle = newTitle
                                    }
                                },
                                onSeekAudio: { sec in
                                    Haptics.light()
                                    player.seek(to: sec)
                                    if !player.isPlaying { player.play() }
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
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Pinned Native Audio Transport Bar (keeps podcast audio rolling while watching 1080p films or spinning molecules!)
                if let playingEp = player.activeEpisode {
                    MolecularSheetAudioBar(player: player, clock: player.clock, episode: playingEp)
                }
            }
            .background(Color(red: 0.024, green: 0.039, blue: 0.078).ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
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
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Haptics.light()
                        videoCtrl.stopAndRelease()
                        onOpenInSafari(activeStandaloneURL)
                    } label: {
                        Image(systemName: "safari")
                            .foregroundStyle(ResonancePalette.cyan)
                    }
                    .accessibilityLabel("Open Full Page in Browser")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        Haptics.selection()
                        videoCtrl.stopAndRelease()
                        onDismiss()
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(ResonancePalette.cyan)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func switchTo(_ target: MolecularViewerTarget) {
        Haptics.selection()
        if !target.isNativeVideo {
            videoCtrl.stopAndRelease()
        }
        if !target.isNativeVideo && !target.isVideoCatalog {
            let prevWasWeb = !currentTarget.isNativeVideo && !currentTarget.isVideoCatalog
            if !prevWasWeb || target.isMechanism != currentTarget.isMechanism || target.isStudio != currentTarget.isStudio {
                isViewerLoaded = false
            }
        }
        currentTarget = target
        activeStandaloneURL = target.standaloneURL
        activeSubtitle = nil
    }

    private func switcherChip(
        _ title: String,
        active: Bool,
        activeColor: Color,
        activeForeground: Color = .black,
        borderColor: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption2.weight(.heavy))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(active ? activeColor : ResonancePalette.background)
                .foregroundStyle(active ? activeForeground : .white)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(active ? activeColor : borderColor, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
