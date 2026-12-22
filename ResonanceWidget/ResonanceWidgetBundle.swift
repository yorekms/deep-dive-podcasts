import SwiftUI
import WidgetKit

@main
struct ResonanceWidgetBundle: WidgetBundle {
    var body: some Widget {
        ResonancePlayerWidget()
    }
}

struct ResonanceWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct ResonanceTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> ResonanceWidgetEntry {
        ResonanceWidgetEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (ResonanceWidgetEntry) -> Void) {
        let snap = context.isPreview ? .placeholder : (WidgetSharedStore.load() ?? .placeholder)
        completion(ResonanceWidgetEntry(date: Date(), snapshot: snap))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ResonanceWidgetEntry>) -> Void) {
        let now = Date()
        let snap = WidgetSharedStore.load() ?? .placeholder

        if snap.isPlaying {
            // Generate smooth 1-minute estimated progress updates while playing
            var entries: [ResonanceWidgetEntry] = []
            for minuteOffset in 0..<12 {
                let entryDate = now.addingTimeInterval(Double(minuteOffset) * 60.0)
                entries.append(ResonanceWidgetEntry(date: entryDate, snapshot: snap))
            }
            let nextRefresh = now.addingTimeInterval(12 * 60.0)
            completion(Timeline(entries: entries, policy: .after(nextRefresh)))
        } else {
            // Zero background wakes while paused; main app reloads immediately on any user action
            let entry = ResonanceWidgetEntry(date: now, snapshot: snap)
            completion(Timeline(entries: [entry], policy: .never))
        }
    }
}

struct ResonancePlayerWidget: Widget {
    let kind: String = "ResonancePlayerWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ResonanceTimelineProvider()) { entry in
            ResonanceWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Resonance Player")
        .description("Play/pause, skip to next unplayed, mark listened, shuffle, and browse your Up-Next queue right from your Home Screen & Lock Screen.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline
        ])
    }
}
