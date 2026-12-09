import WidgetKit
import SwiftUI
import ActivityKit

struct Entry: TimelineEntry { let date: Date; let s: WidgetSummary }

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, s: WidgetSummary(streak: 5, best: 12, month: 14, week: [true, true, false, false, false], lastName: "Push", lastDate: .now)) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: .now, s: WidgetSummary.load())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Entry(date: .now, s: WidgetSummary.load())], policy: .after(Date().addingTimeInterval(3600))))
    }
}

let flame = Color(red: 1, green: 0.416, blue: 0.169)
let blue = Color(red: 0.039, green: 0.518, blue: 1)

struct StreakView: View {
    let s: WidgetSummary
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Image(systemName: "flame.fill").foregroundStyle(flame).font(.system(size: 18))
            Spacer()
            Text("\(s.streak)").font(.system(size: 44, weight: .light)).foregroundStyle(.white)
            Text("days · best \(s.best)").font(.system(size: 12, weight: .light)).foregroundStyle(.gray)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct WeekView: View {
    let s: WidgetSummary
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ForEach(0..<5, id: \.self) { i in
                    VStack(spacing: 5) {
                        Circle().fill(s.week[i] ? blue : Color(white: 0.18)).frame(width: 18, height: 18)
                        Text(["M", "T", "W", "T", "F"][i]).font(.system(size: 10)).foregroundStyle(.gray)
                    }
                }
            }
            Spacer()
            if !s.lastName.isEmpty, let d = s.lastDate {
                Text("Last: \(s.lastName) · \(d.formatted(.dateTime.month(.abbreviated).day()))")
                    .font(.system(size: 12, weight: .light)).foregroundStyle(.gray)
            }
            Text("\(s.month) days this month").font(.system(size: 12, weight: .light)).foregroundStyle(.gray)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct FitnessWidgetView: View {
    @Environment(\.widgetFamily) var family
    let e: Entry
    var body: some View {
        Group {
            if family == .systemSmall { StreakView(s: e.s) }
            else { HStack(spacing: 20) { StreakView(s: e.s).frame(width: 110); WeekView(s: e.s) } }
        }
        .containerBackground(Color.black, for: .widget)
    }
}

struct FitnessHomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FitnessHome", provider: Provider()) { FitnessWidgetView(e: $0) }
            .configurationDisplayName("Streak")
            .description("Your weekday streak and this week.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct RestLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RestAttributes.self) { ctx in
            HStack {
                Text("Rest").font(.system(size: 16, weight: .light)).foregroundStyle(.gray)
                Spacer()
                Text(timerInterval: Date()...max(ctx.state.end, Date().addingTimeInterval(1)), countsDown: true)
                    .font(.system(size: 34, weight: .light)).monospacedDigit().foregroundStyle(.white)
                    .multilineTextAlignment(.trailing)
            }.padding(18).activityBackgroundTint(.black)
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Text("Rest").foregroundStyle(.gray) }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: Date()...max(ctx.state.end, Date().addingTimeInterval(1)), countsDown: true).monospacedDigit().frame(width: 70)
                }
            } compactLeading: { Image(systemName: "timer").foregroundStyle(blue) }
              compactTrailing: { Text(timerInterval: Date()...max(ctx.state.end, Date().addingTimeInterval(1)), countsDown: true).monospacedDigit().frame(width: 40) }
              minimal: { Image(systemName: "timer").foregroundStyle(blue) }
        }
    }
}

@main
struct FitnessWidgets: WidgetBundle {
    var body: some Widget {
        FitnessHomeWidget()
        RestLiveActivity()
    }
}
