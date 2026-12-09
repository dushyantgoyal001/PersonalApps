import SwiftUI
import Charts

/// Simple chart of how often a habit was done: last month, 6 months or a year.
struct HabitTrendView: View {
    let habit: Habit
    @AppStorage("weekStart") private var weekStart = 2
    @State private var range: Range = .month

    enum Range: String, CaseIterable, Identifiable {
        case month = "Month", sixMonths = "6 months", year = "Year"
        var id: String { rawValue }
        var component: Calendar.Component {
            switch self { case .month: return .day; case .sixMonths: return .weekOfYear; case .year: return .month }
        }
        var buckets: Int {
            switch self { case .month: return 30; case .sixMonths: return 26; case .year: return 12 }
        }
    }

    private struct Bar: Identifiable { let start: Date; let value: Int; let crossed: Int; var id: Date { start } }

    private func bars(_ cal: Calendar) -> [Bar] {
        let today = cal.startOfDay(for: .now)
        let comp = range.component
        func start(_ d: Date) -> Date {
            switch comp {
            case .day: return cal.startOfDay(for: d)
            case .weekOfYear: return cal.dateInterval(of: .weekOfYear, for: d)?.start ?? d
            default: return cal.dateInterval(of: .month, for: d)?.start ?? d
            }
        }
        var sums: [Date: Int] = [:], crosses: [Date: Int] = [:]
        for c in habit.checkIns {
            let k = start(c.date)
            if c.count > 0 { sums[k, default: 0] += c.count } else if c.crossed { crosses[k, default: 0] += 1 }
        }
        let current = start(today)
        return (0..<range.buckets).reversed().compactMap { i in
            guard let s = cal.date(byAdding: comp, value: -i, to: current) else { return nil }
            return Bar(start: s, value: sums[s] ?? 0, crossed: crosses[s] ?? 0)
        }
    }

    var body: some View {
        var cal = Calendar(identifier: .gregorian)
        let _ = cal.firstWeekday = weekStart
        let data = bars(cal)
        let total = data.reduce(0) { $0 + $1.value }
        let missed = data.reduce(0) { $0 + $1.crossed }
        let unit = range == .month ? "day" : (range == .sixMonths ? "week" : "month")

        VStack(alignment: .leading, spacing: 12) {
            Picker("Range", selection: $range) {
                ForEach(Range.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(total)").font(.serif(34)).foregroundStyle(Theme.ink)
                Text("done" + (missed > 0 ? " · \(missed) missed" : ""))
                    .font(.subheadline).foregroundStyle(Theme.mute)
            }

            Chart(data) { b in
                AreaMark(x: .value("Date", b.start), y: .value("Done", b.value))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(LinearGradient(colors: [Theme.done.opacity(0.35), Theme.done.opacity(0)],
                                                    startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Date", b.start), y: .value("Done", b.value))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Theme.done)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                if range != .month {
                    PointMark(x: .value("Date", b.start), y: .value("Done", b.value))
                        .foregroundStyle(Theme.done)
                        .symbolSize(18)
                }
            }
            .chartYAxis { AxisMarks(position: .leading) { _ in AxisGridLine().foregroundStyle(Theme.line); AxisValueLabel() } }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { _ in AxisValueLabel(format: range == .year
                    ? .dateTime.month(.narrow) : .dateTime.day().month(.abbreviated)) }
            }
            .frame(height: 160)

            Text("Times done per \(unit)").font(.caption).foregroundStyle(Theme.mute)
        }
    }
}

/// Opens from the Today list when you tap a habit's name.
struct HabitTrendSheet: View {
    @Environment(\.dismiss) private var dismiss
    let habit: Habit

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(habit.name).font(.serif(30)).foregroundStyle(Theme.ink)
                    HabitTrendView(habit: habit)
                }
                .padding(20)
            }
            .background(Theme.bg)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
