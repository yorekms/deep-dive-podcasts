import Combine
import SwiftUI
import UIKit
import WebKit

// MARK: - SwiftUI Environment Action for Launching the Live 3D Molecular Stage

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

// MARK: - Native Audio-Synced WKWebView for 131-Model Molecular Cinema, 1,604-PDB Atlas & 6-Archetype Mechanism Lab

private struct MolecularWebView: UIViewRepresentable {
    let target: MolecularViewerTarget
    let player: AudioPlayerEngine
    let onReady: () -> Void
    let onSelectedURLChange: (URL, String?) -> Void
    let onSeekAudio: (Double) -> Void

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
        private var loadedKindIsMechanism: Bool? = nil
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
            let prevMech = loadedKindIsMechanism
            lastLoadedTargetId = target.id
            loadedKindIsMechanism = target.isMechanism

            if isPageReady, prevMech == target.isMechanism {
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
                }
                sendMessageToPage(payload)
            } else {
                isPageReady = false
                let req = URLRequest(url: target.embedURL, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 30)
                webView.load(req)
            }
        }

        private func pushTimeIfNeeded(_ seconds: Double, force: Bool) {
            guard isPageReady, loadedKindIsMechanism == false, let ep = player.activeEpisode else { return }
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
            // Fallback readiness nudge if page finished loading before CRPCinemaReady fired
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

// MARK: - Interactive 3D Molecular Stage Sheet

struct MolecularViewerSheet: View {
    let initialTarget: MolecularViewerTarget
    @ObservedObject var catalog: CatalogService
    @ObservedObject var player: AudioPlayerEngine
    let onOpenInSafari: (URL) -> Void
    let onDismiss: () -> Void

    @State private var currentTarget: MolecularViewerTarget
    @State private var activeStandaloneURL: URL
    @State private var activeSubtitle: String?
    @State private var isViewerLoaded: Bool = false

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

    private var episodeHeroes: [MolecularCinemaHero] {
        guard let ep = contextEpisode else { return [] }
        let direct = catalog.cinemaHeroes(for: ep)
        return direct.isEmpty ? catalog.relatedCinemaHeroes(for: ep) : direct
    }

    private var episodeMechanism: MechanismLabRig? {
        guard let ep = contextEpisode else { return nil }
        return catalog.mechanismRig(for: ep)
    }

    private var isSyncedToPlaying: Bool {
        guard let ep = player.activeEpisode else { return false }
        switch currentTarget.kind {
        case .mechanism(let rig):
            return ep.epNumber == rig.ep
        case .hero(let slug, _, _):
            return catalog.cinemaHeroes(for: ep).contains(where: { $0.slug == slug })
        default:
            return false
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Quick Model Switcher Strip (Mechanism Lab · 80 nm Showcases · Molecular Heroes · Episode PDBs · 1,604 Atlas)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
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

                        let isAtlasActive: Bool = {
                            if case .atlasLibrary = currentTarget.kind { return true }
                            return false
                        }()
                        switcherChip(
                            "📖 1,604 Atlas",
                            active: isAtlasActive,
                            activeColor: ResonancePalette.purple,
                            borderColor: ResonancePalette.purple.opacity(0.55)
                        ) {
                            switchTo(MolecularViewerTarget(
                                kind: .atlasLibrary,
                                driveId: contextEpisode?.driveId,
                                epNumber: contextEpisode?.epNumber
                            ))
                        }

                        let isCinemaActive: Bool = {
                            if case .cinemaLibrary = currentTarget.kind { return true }
                            return false
                        }()
                        switcherChip(
                            "🎬 All \(max(131, catalog.cinemaHeroes.count))",
                            active: isCinemaActive,
                            activeColor: ResonancePalette.cyan,
                            borderColor: Color.white.opacity(0.18)
                        ) {
                            switchTo(MolecularViewerTarget(
                                kind: .cinemaLibrary,
                                driveId: contextEpisode?.driveId,
                                epNumber: contextEpisode?.epNumber
                            ))
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .background(ResonancePalette.card)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                }

                // Interactive 3D WebGL Viewport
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
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Pinned Native Audio Transport Bar (keeps podcast audio rolling while spinning molecules!)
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
                        if isSyncedToPlaying {
                            Text(currentTarget.isMechanism ? "● 36f Live Mechanism" : "● Audio Synced")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(currentTarget.isMechanism ? ResonancePalette.amber : ResonancePalette.emerald)
                        }
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Haptics.light()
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
        if target.isMechanism != currentTarget.isMechanism {
            isViewerLoaded = false
        }
        currentTarget = target
        activeStandaloneURL = target.standaloneURL
        activeSubtitle = nil
    }

    private func switcherChip(
        _ title: String,
        active: Bool,
        activeColor: Color,
        borderColor: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption2.weight(.heavy))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(active ? activeColor : ResonancePalette.background)
                .foregroundStyle(active ? .black : .white)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(active ? activeColor : borderColor, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
