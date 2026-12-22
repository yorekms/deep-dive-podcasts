import AppIntents
import SwiftUI
import UIKit
import WidgetKit

// MARK: - Root Widget View Router

struct ResonanceWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ResonanceWidgetEntry

    private var snap: WidgetSnapshot { entry.snapshot }
    private var ep: WidgetEpisodeSummary? { snap.activeEpisode }
    private var accent: Color { Color.widgetHex(ep?.accentHex ?? "#06B6D4") }
    private var progress: Double { snap.progressFraction(at: entry.date) }
    private var remaining: Double { snap.remainingTime(at: entry.date) }

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                smallHomeView
            case .systemMedium:
                mediumHomeView
            case .systemLarge:
                largeHomeView
            case .accessoryCircular:
                lockCircularView
            case .accessoryRectangular:
                lockRectangularView
            case .accessoryInline:
                lockInlineView
            default:
                mediumHomeView
            }
        }
        .widgetURL(URL(string: "resonance://player"))
        .containerBackground(for: .widget) {
            if isHomeScreenFamily {
                ZStack {
                    LinearGradient(
                        colors: [Color(red: 0.039, green: 0.067, blue: 0.129), Color(red: 0.063, green: 0.102, blue: 0.192)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    RadialGradient(
                        colors: [accent.opacity(0.24), Color.clear],
                        center: .topLeading,
                        startRadius: 8,
                        endRadius: 210
                    )
                }
            } else {
                Color.clear
            }
        }
    }

    private var isHomeScreenFamily: Bool {
        switch family {
        case .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge:
            return true
        default:
            return false
        }
    }

    // MARK: - Home Screen: Small

    private var smallHomeView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                WidgetHubArtworkView(
                    hubSlug: ep?.primaryHub ?? "biophysics",
                    accent: accent,
                    size: 46,
                    cornerRadius: 11
                )

                Spacer(minLength: 4)

                Button(intent: TogglePlaybackWidgetIntent()) {
                    Image(systemName: snap.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 14, weight: .black))
                        .foregroundStyle(.black)
                        .frame(width: 34, height: 34)
                        .background(accent)
                        .clipShape(Circle())
                        .shadow(color: accent.opacity(0.4), radius: 6, y: 2)
                }
                .buttonStyle(.plain)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text((ep?.channelTitle ?? "RESONANCE").uppercased())
                    .font(.system(size: 9, weight: .heavy))
                    .foregroundStyle(accent)
                    .lineLimit(1)

                Text(ep?.title ?? "Tap to start listening")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 4) {
                WidgetProgressBar(progress: progress, accent: accent)

                HStack(spacing: 4) {
                    if snap.isCurrentListened {
                        Label("Listened", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Color.widgetHex("#10B981"))
                    } else if snap.isPlaying {
                        Label(WidgetClockFormatter.remainingShort(remaining), systemImage: "waveform")
                            .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(accent)
                    } else {
                        Text(ep != nil ? WidgetClockFormatter.remainingShort(remaining) : "Deep Dive Network")
                            .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.68))
                    }
                    Spacer(minLength: 0)
                    if ep?.hasVideo == true {
                        Text("🎬")
                            .font(.system(size: 10))
                    } else if ep?.has3D == true {
                        Text("🧬")
                            .font(.system(size: 10))
                    }
                }
            }
        }
    }

    // MARK: - Home Screen: Medium

    private var mediumHomeView: some View {
        VStack(alignment: .leading, spacing: 10) {
            heroHeaderRow(artSize: 56)

            WidgetProgressBar(progress: progress, accent: accent)

            interactiveControlStrip
        }
    }

    // MARK: - Home Screen: Large (Now Playing + Controls + Next 3 Unplayed Queue)

    private var largeHomeView: some View {
        VStack(alignment: .leading, spacing: 10) {
            heroHeaderRow(artSize: 60)

            WidgetProgressBar(progress: progress, accent: accent)

            interactiveControlStrip

            Rectangle()
                .fill(Color.white.opacity(0.10))
                .frame(height: 1)

            HStack {
                Text("UP NEXT")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(.white.opacity(0.62))
                Spacer()
                if snap.listenedCount > 0 {
                    Text("✓ \(snap.listenedCount) listened")
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .foregroundStyle(Color.widgetHex("#10B981"))
                } else if snap.totalEpisodesCount > 0 {
                    Text("\(snap.totalEpisodesCount) episodes")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.5))
                }
            }

            if snap.upNext.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(accent)
                    Text("Tap Shuffle to start a random unplayed Deep Dive.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                VStack(spacing: 8) {
                    ForEach(snap.upNext.prefix(3)) { item in
                        upNextRow(item)
                    }
                }
            }

            Spacer(minLength: 0)
        }
    }

    private func heroHeaderRow(artSize: CGFloat) -> some View {
        HStack(alignment: .center, spacing: 11) {
            WidgetHubArtworkView(
                hubSlug: ep?.primaryHub ?? "biophysics",
                accent: accent,
                size: artSize,
                cornerRadius: 12
            )

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text((ep?.channelTitle ?? "RESONANCE").uppercased())
                        .font(.system(size: 9.5, weight: .heavy))
                        .foregroundStyle(accent)
                        .lineLimit(1)

                    if ep?.hasVideo == true {
                        Text("1080p")
                            .font(.system(size: 8.5, weight: .black))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.widgetHex("#F43F5E").opacity(0.28))
                            .foregroundStyle(Color.widgetHex("#FB7185"))
                            .clipShape(Capsule())
                    } else if ep?.has3D == true {
                        Text("3D")
                            .font(.system(size: 8.5, weight: .black))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.widgetHex("#06B6D4").opacity(0.25))
                            .foregroundStyle(Color.widgetHex("#22D3EE"))
                            .clipShape(Capsule())
                    }

                    Spacer(minLength: 2)

                    Text(ep != nil ? WidgetClockFormatter.remainingShort(remaining) : "")
                        .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                }

                Text(ep?.title ?? "Open Resonance to pick a Deep Dive")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var interactiveControlStrip: some View {
        HStack(spacing: 7) {
            Button(intent: TogglePlaybackWidgetIntent()) {
                Label(snap.isPlaying ? "Pause" : "Play", systemImage: snap.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 11.5, weight: .heavy))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(accent)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)

            Button(intent: NextUnplayedWidgetIntent()) {
                Label("Next", systemImage: "forward.end.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.11))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)

            Button(intent: MarkListenedAndSkipWidgetIntent()) {
                Label("Done", systemImage: snap.isCurrentListened ? "checkmark.circle.fill" : "checkmark.circle")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.widgetHex("#34D399"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.widgetHex("#10B981").opacity(0.18))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)

            Button(intent: SurpriseMeWidgetIntent()) {
                Image(systemName: "shuffle")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.widgetHex("#22D3EE"))
                    .frame(width: 31, height: 29)
                    .background(Color.widgetHex("#06B6D4").opacity(0.16))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
        }
    }

    private func upNextRow(_ item: WidgetEpisodeSummary) -> some View {
        let rowAccent = Color.widgetHex(item.accentHex)
        return HStack(spacing: 9) {
            Link(destination: item.deepLinkURL) {
                HStack(spacing: 9) {
                    WidgetHubArtworkView(
                        hubSlug: item.primaryHub,
                        accent: rowAccent,
                        size: 34,
                        cornerRadius: 8
                    )
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(item.title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        HStack(spacing: 4) {
                            Text(item.channelTitle)
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(rowAccent)
                                .lineLimit(1)
                            Text("· \(WidgetClockFormatter.compactDuration(item.durationSeconds))")
                                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.58))
                            if item.hasVideo {
                                Text("· 🎬")
                                    .font(.system(size: 9))
                            } else if item.has3D {
                                Text("· 🧬")
                                    .font(.system(size: 9))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Button(intent: PlaySpecificEpisodeWidgetIntent(driveId: item.driveId)) {
                Image(systemName: "play.fill")
                    .font(.system(size: 10, weight: .black))
                    .foregroundStyle(rowAccent)
                    .frame(width: 26, height: 26)
                    .background(rowAccent.opacity(0.18))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    // MARK: - Lock Screen & StandBy Views

    private var lockCircularView: some View {
        Gauge(value: max(0.02, progress)) {
            Image(systemName: snap.isPlaying ? "waveform" : "headphones")
        } currentValueLabel: {
            Image(systemName: snap.isPlaying ? "waveform" : "play.fill")
                .font(.system(size: 14, weight: .bold))
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetAccentable()
    }

    private var lockRectangularView: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: snap.isPlaying ? "waveform" : "headphones")
                    .font(.system(size: 10, weight: .bold))
                Text((ep?.channelTitle ?? "RESONANCE").uppercased())
                    .font(.system(size: 10, weight: .heavy))
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(ep != nil ? WidgetClockFormatter.remainingShort(remaining) : "")
                    .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                    .opacity(0.8)
            }
            .widgetAccentable()

            Text(ep?.title ?? "Resume your Deep Dive")
                .font(.system(size: 12, weight: .bold))
                .lineLimit(1)

            ProgressView(value: progress)
                .progressViewStyle(.linear)
                .widgetAccentable()
        }
    }

    private var lockInlineView: some View {
        HStack(spacing: 4) {
            Image(systemName: snap.isPlaying ? "waveform" : "headphones")
            if let ep {
                Text("\(ep.channelTitle) · \(WidgetClockFormatter.remainingShort(remaining))")
            } else {
                Text("Resonance Deep Dive")
            }
        }
    }
}

// MARK: - Shared Widget UI Primitives

private struct WidgetProgressBar: View {
    let progress: Double
    let accent: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.14))
                Capsule()
                    .fill(accent)
                    .frame(width: max(4, geo.size.width * CGFloat(min(1, max(0, progress)))))
            }
        }
        .frame(height: 4)
    }
}

private struct WidgetHubArtworkView: View {
    let hubSlug: String
    let accent: Color
    let size: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        Group {
            if let uiImage = UIImage(named: "hub-cover-\(hubSlug)") {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    LinearGradient(
                        colors: [accent.opacity(0.45), Color(red: 0.06, green: 0.10, blue: 0.20)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: size * 0.45))
                        .foregroundStyle(accent)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(accent.opacity(0.35), lineWidth: 1)
        )
    }
}
