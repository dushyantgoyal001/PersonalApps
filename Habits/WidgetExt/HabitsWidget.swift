import WidgetKit
import SwiftUI
import SwiftData
import AppIntents

struct ToggleHabitWidgetIntent: AppIntent {
    static var title: LocalizedStringResource = "Tick habit"
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Habit id") var habitID: String

    init() {}
    init(habitID: String) { self.habitID = habitID }

    @MainActor
    func perform() async throws -> some IntentResult {
        let context = ModelContext(AppData.container)
        let all = (try? context.fetch(FetchDescriptor<Habit>())) ?? []
        if let h = all.first(where: { $0.id.uuidString == habitID }) {
            let engine = HabitEngine.make(weekStart: AppData.weekStart)
            HabitActions(context: context, engine: engine).tap(h, on: engine.calendar.startOfDay(for: .now))
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct HabitsEntry: TimelineEntry {
    let date: Date
    let summary: TodaySummary
}

struct HabitsProvider: TimelineProvider {
    func placeholder(in context: Context) -> HabitsEntry {
        HabitsEntry(date: .now, summary: TodaySummary(items: [
            .init(id: "1", name: "Drink water", done: true),
            .init(id: "2", name: "Read 20 min", done: false),
        ]))
    }

    func getSnapshot(in context: Context, completion: @escaping (HabitsEntry) -> Void) {
        Task { @MainActor in completion(HabitsEntry(date: .now, summary: TodaySummary.load())) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HabitsEntry>) -> Void) {
        Task { @MainActor in
            let entry = HabitsEntry(date: .now, summary: TodaySummary.load())
            // Refresh after midnight, when a new day starts.
            let cal = Calendar.current
            let next = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: .now)) ?? .now.addingTimeInterval(3600)
            completion(Timeline(entries: [entry], policy: .after(next)))
        }
    }
}

struct HabitsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: HabitsEntry

    var body: some View {
        let s = entry.summary
        switch family {
        #if os(iOS)
        case .accessoryCircular:
            Gauge(value: Double(s.doneCount), in: 0...Double(max(s.total, 1))) {
                EmptyView()
            } currentValueLabel: {
                Text("\(s.doneCount)/\(s.total)").font(.system(size: 14, weight: .semibold))
            }
            .gaugeStyle(.accessoryCircularCapacity)
        case .accessoryInline:
            Text(s.items.first(where: { !$0.done }).map { "Next: \($0.name)" } ?? "\(s.doneCount)/\(s.total) habits done")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text("Today · \(s.doneCount)/\(s.total)").font(.caption.weight(.semibold))
                ForEach(s.items.prefix(3)) { item in
                    Button(intent: ToggleHabitWidgetIntent(habitID: item.id)) {
                        HStack(spacing: 4) {
                            Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                            Text(item.name).lineLimit(1)
                        }
                        .font(.caption)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(.clear, for: .widget)
        #endif
        case .systemSmall:
            VStack(alignment: .leading, spacing: 8) {
                Text("Today").font(.caption).foregroundStyle(Theme.mute)
                Spacer()
                Text("\(s.doneCount)/\(s.total)")
                    .font(.system(size: 40, weight: .light, design: .serif))
                    .foregroundStyle(Theme.ink)
                Text(s.total > 0 && s.doneCount == s.total ? "All done" : "habits done")
                    .font(.caption).foregroundStyle(Theme.mute)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(Theme.bg, for: .widget)
        default:
            let shown = Array(s.items.prefix(3))
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Today").font(.caption).foregroundStyle(Theme.mute)
                    Spacer()
                    Text("\(s.doneCount)/\(s.total)").font(.caption).foregroundStyle(Theme.mute)
                }
                ForEach(shown) { item in
                    Button(intent: ToggleHabitWidgetIntent(habitID: item.id)) {
                        HStack(spacing: 10) {
                            ZStack {
                                Circle().stroke(item.done ? Theme.done : Theme.ink, lineWidth: 1.5)
                                if item.done { Circle().fill(Theme.done) }
                            }
                            .frame(width: 20, height: 20)
                            Text(item.name)
                                .font(.system(size: 15))
                                .foregroundStyle(item.done ? Theme.mute : Theme.ink)
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                }
                if s.items.count > shown.count {
                    Text("+\(s.items.count - shown.count) more").font(.caption2).foregroundStyle(Theme.mute)
                }
                Spacer(minLength: 0)
            }
            .containerBackground(Theme.bg, for: .widget)
        }
    }
}

struct HabitsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HabitsWidget", provider: HabitsProvider()) { entry in
            HabitsWidgetView(entry: entry)
        }
        .configurationDisplayName("Habits")
        .description("Your 3 focus habits for today. Tap one to mark it done.")
        #if os(iOS)
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryInline, .accessoryRectangular])
        #else
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        #endif
    }
}

@main
struct HabitsWidgetBundle: WidgetBundle {
    var body: some Widget { HabitsWidget() }
}
