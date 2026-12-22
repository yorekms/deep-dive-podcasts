import Foundation
import SwiftUI
import WidgetKit

// MARK: - Shared App Group Contract (Main App <-> ResonanceWidget Extension)

enum ResonanceAppGroup {
    static let id = "group.io.github.yorekms.resonance"
    static let snapshotKey = "resonance_widget_snapshot_v1"
}

struct WidgetEpisodeSummary: Codable, Hashable, Identifiable, Sendable {
    var id: String { driveId }
    let driveId: String
    let title: String
    let channelTitle: String
    let primaryHub: String
    let accentHex: String
    let durationSeconds: Double
    let hasVideo: Bool
    let has3D: Bool

    var hubAssetName: String {
        "hub-cover-\(primaryHub)"
    }

    var deepLinkURL: URL {
        let enc = driveId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? driveId
        return URL(string: "resonance://play?driveId=\(enc)") ?? URL(string: "resonance://player")!
    }
}

struct WidgetSnapshot: Codable, Hashable, Sendable {
    let updatedAt: Date
    let activeEpisode: WidgetEpisodeSummary?
    let isPlaying: Bool
    let currentTime: Double
    let duration: Double
    let isCurrentListened: Bool
    let playbackRate: Double
    let upNext: [WidgetEpisodeSummary]
    let listenedCount: Int
    let totalEpisodesCount: Int

    func estimatedCurrentTime(at date: Date = Date()) -> Double {
        guard duration > 0 else { return max(0, currentTime) }
        guard isPlaying else { return min(duration, max(0, currentTime)) }
        let elapsed = max(0, date.timeIntervalSince(updatedAt)) * max(0.5, playbackRate)
        return min(duration, max(0, currentTime + elapsed))
    }

    func progressFraction(at date: Date = Date()) -> Double {
        guard duration > 1 else { return 0 }
        return min(1.0, max(0.0, estimatedCurrentTime(at: date) / duration))
    }

    func remainingTime(at date: Date = Date()) -> Double {
        guard duration > 0 else { return 0 }
        return max(0, duration - estimatedCurrentTime(at: date))
    }

    static let placeholder = WidgetSnapshot(
        updatedAt: Date(),
        activeEpisode: WidgetEpisodeSummary(
            driveId: "placeholder-1",
            title: "When the Folding Clock Breaks: CFTR Chloride Channel & Ivacaftor",
            channelTitle: "Biophysics & Physiology",
            primaryHub: "biophysics",
            accentHex: "#06B6D4",
            durationSeconds: 3240,
            hasVideo: true,
            has3D: true
        ),
        isPlaying: false,
        currentTime: 1120,
        duration: 3240,
        isCurrentListened: false,
        playbackRate: 1.0,
        upNext: [
            WidgetEpisodeSummary(
                driveId: "placeholder-2",
                title: "The Rotary Engine of Life: ATP Synthase Proton Turbines",
                channelTitle: "Biophysics & Physiology",
                primaryHub: "biophysics",
                accentHex: "#06B6D4",
                durationSeconds: 2880,
                hasVideo: true,
                has3D: true
            ),
            WidgetEpisodeSummary(
                driveId: "placeholder-3",
                title: "KRAS G12C Covalent Traps & Sotorasib Switch-II Dynamics",
                channelTitle: "Oncology",
                primaryHub: "oncology",
                accentHex: "#F43F5E",
                durationSeconds: 2640,
                hasVideo: true,
                has3D: true
            ),
            WidgetEpisodeSummary(
                driveId: "placeholder-4",
                title: "GLP-1 Receptor Agonists: Incretin Signaling & Beyond",
                channelTitle: "Clinical Trials",
                primaryHub: "clinical-trials",
                accentHex: "#10B981",
                durationSeconds: 3060,
                hasVideo: false,
                has3D: true
            )
        ],
        listenedCount: 42,
        totalEpisodesCount: 2454
    )
}

enum WidgetSharedStore {
    static func load() -> WidgetSnapshot? {
        guard let defaults = UserDefaults(suiteName: ResonanceAppGroup.id),
              let data = defaults.data(forKey: ResonanceAppGroup.snapshotKey) else {
            return nil
        }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    static func save(_ snapshot: WidgetSnapshot, reloadTimelines: Bool = true) {
        guard let defaults = UserDefaults(suiteName: ResonanceAppGroup.id),
              let data = try? JSONEncoder().encode(snapshot) else {
            return
        }
        defaults.set(data, forKey: ResonanceAppGroup.snapshotKey)
        if reloadTimelines {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}

// MARK: - Lightweight Formatting & Color Utilities Shared Across Targets

enum WidgetClockFormatter {
    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }

    static func remainingShort(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds > 0 else { return "Done" }
        let mins = Int((seconds / 60.0).rounded(.up))
        if mins < 1 { return "<1m left" }
        if mins >= 60 {
            let h = mins / 60
            let rem = mins % 60
            return rem > 0 ? "\(h)h \(rem)m left" : "\(h)h left"
        }
        return "\(mins)m left"
    }

    static func compactDuration(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds > 0 else { return "40m" }
        let mins = max(1, Int((seconds / 60.0).rounded()))
        if mins >= 60 {
            let h = mins / 60
            let rem = mins % 60
            return rem > 0 ? "\(h)h \(rem)m" : "\(h)h"
        }
        return "\(mins)m"
    }
}

extension Color {
    static func widgetHex(_ hex: String) -> Color {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = (int >> 16, (int >> 8) & 0xFF, int & 0xFF)
        case 8:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (6, 182, 212)
        }
        return Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, opacity: 1)
    }
}
