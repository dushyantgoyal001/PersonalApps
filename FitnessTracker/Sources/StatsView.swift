import SwiftUI
import Charts

struct StatsView: View {
    @Environment(Store.self) var store
    @State private var historyFor: Name?

    func card(_ title: String, _ value: String, now: Double, prev: Double, lowerIsBetter: Bool = false) -> some View {
        let up = now >= prev
        let good = lowerIsBetter ? now <= prev : up
        return VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.lt(12)).foregroundStyle(T.mute)
            Text(value).font(.lt(28))
            HStack(spacing: 4) {
                Image(systemName: up ? "arrow.up" : "arrow.down").font(.system(size: 10, weight: .semibold))
                Text("\(fmtKg(prev)) last month").font(.lt(12))
            }.foregroundStyle(good ? T.green : Color.red)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(T.card, in: RoundedRectangle(cornerRadius: 14))
    }

    var body: some View {
        let s = store.streak()
        let wk = store.weeklyCounts()
        let top = max(1, wk.map(\.1).max() ?? 1)
        let ws = store.series("Weight")
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    WeekCard(weeks: store.weekSummaries(count: 2))
                    HStack(spacing: 12) {
                        card("Workouts · \(Date().formatted(.dateTime.month(.abbreviated)))", "\(store.count(inMonthOffset: 0))",
                             now: Double(store.count(inMonthOffset: 0)), prev: Double(store.count(inMonthOffset: -1)))
                        NavigationLink(destination: MeasurementsView()) {
                            card("Body", ws.last.map { "\(fmtKg($0.value)) kg" } ?? "—",
                                 now: ws.last?.value ?? 0, prev: ws.dropLast().last?.value ?? ws.last?.value ?? 0, lowerIsBetter: true)
                        }.buttonStyle(.plain)
                    }
                    HStack {
                        Image(systemName: "flame.fill").foregroundStyle(T.flame)
                        Text("\(s.current)").font(.lt(20))
                        Text("days").font(.lt(13)).foregroundStyle(T.mute)
                        Spacer()
                        Text("Best \(s.best)").font(.lt(13)).foregroundStyle(T.mute)
                    }.padding(16).background(T.card, in: RoundedRectangle(cornerRadius: 12))

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Workouts per week").font(.lt(13)).foregroundStyle(T.mute)
                        HStack(alignment: .bottom, spacing: 8) {
                            ForEach(Array(wk.enumerated()), id: \.offset) { i, p in
                                VStack(spacing: 4) {
                                    Text(p.1 > 0 ? "\(p.1)" : "").font(.lt(11)).frame(height: 14)
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(i == wk.count - 1 ? T.blue : Color(red: 0.16, green: 0.19, blue: 0.27))
                                        .frame(height: max(4, 110 * CGFloat(p.1) / CGFloat(top)))
                                }.frame(maxWidth: .infinity)
                            }
                        }.frame(height: 130, alignment: .bottom)
                        HStack {
                            Text(wk.first!.0.formatted(.dateTime.month(.abbreviated).day()))
                            Spacer()
                            Text(wk.last!.0.formatted(.dateTime.month(.abbreviated).day()))
                        }.font(.lt(10)).foregroundStyle(T.mute)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Personal records").font(.lt(13)).foregroundStyle(T.mute).padding(.bottom, 6)
                        let recs = store.records()
                        if recs.isEmpty { Text("Finish a workout to see records").font(.lt(14)).foregroundStyle(T.mute) }
                        ForEach(recs, id: \.0) { r in
                            HStack { Text(r.0).font(.lt(16, .regular)); Spacer(); Text("\(fmtKg(r.1.kg)) kg × \(r.1.reps)").font(.lt(15)).foregroundStyle(.white.opacity(0.85)) }
                                .padding(.vertical, 10)
                            Divider()
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Exercises").font(.lt(13)).foregroundStyle(T.mute).padding(.bottom, 6)
                        ForEach(Array(Set(store.workouts.flatMap { $0.lift.filter { $0.sets.contains(where: \.done) }.map(\.name) })).sorted(), id: \.self) { n in
                            Button { historyFor = Name(id: n) } label: {
                                HStack { Text(n).font(.lt(16, .regular)); Spacer(); Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(T.mute) }
                                    .padding(.vertical, 10).foregroundStyle(.white)
                            }
                            Divider()
                        }
                    }
                }.padding(20)
            }
            .navigationTitle("Stats")
            .sheet(item: $historyFor) { ExerciseHistorySheet(name: $0.id).presentationDetents([.medium, .large]) }
        }
    }
}


// MARK: - Weekly summary

func fmtVolume(_ v: Double) -> String {
    v >= 10000 ? String(format: "%.1f t", v / 1000) : "\(Int(v.rounded()).formatted()) kg"
}

extension Store {
    /// Sets that count: the ticked ones, or all of them when none were ticked.
    func counted(_ e: LoggedEx) -> [LoggedSet] {
        let d = e.sets.filter(\.done); return d.isEmpty ? e.sets : d
    }

    struct WeekSummary: Identifiable {
        var start: Date
        var sessions = 0
        var volume = 0.0
        var minutes = 0
        var prs: [String] = []
        var id: Date { start }
        var end: Date { Calendar.current.date(byAdding: .day, value: 6, to: start)! }
    }

    /// Newest week first. Weeks start on Monday. A PR is a new best set for an
    /// exercise you had done before (one per exercise per workout).
    func weekSummaries(count: Int) -> [WeekSummary] {
        var cal = Calendar(identifier: .gregorian); cal.firstWeekday = 2
        var best: [String: (kg: Double, reps: Int)] = [:]
        var map: [Date: WeekSummary] = [:]
        for w in workouts.sorted(by: { $0.start < $1.start }) {
            let ws = cal.dateInterval(of: .weekOfYear, for: w.start)!.start
            var sum = map[ws] ?? WeekSummary(start: ws)
            sum.sessions += 1; sum.minutes += w.minutes
            for e in w.lift {
                let sets = counted(e)
                sum.volume += sets.reduce(0) { $0 + $1.kg * Double($1.reps) }
                guard let top = sets.max(by: { ($0.kg, $0.reps) < ($1.kg, $1.reps) }) else { continue }
                if let b = best[e.name] {
                    if top.kg > b.kg || (top.kg == b.kg && top.reps > b.reps) {
                        best[e.name] = (top.kg, top.reps)
                        if !sum.prs.contains(e.name) { sum.prs.append(e.name) }
                    }
                } else { best[e.name] = (top.kg, top.reps) }
            }
            map[ws] = sum
        }
        var out: [WeekSummary] = []
        var cur = cal.dateInterval(of: .weekOfYear, for: Date())!.start
        for _ in 0..<count {
            out.append(map[cur] ?? WeekSummary(start: cur))
            cur = cal.date(byAdding: .weekOfYear, value: -1, to: cur)!
        }
        return out
    }
}

struct WeekCard: View {
    let weeks: [Store.WeekSummary]

    func stat(_ title: String, _ value: String, now: Double, prev: Double, unit: String = "") -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.lt(12)).foregroundStyle(T.mute)
            Text(value).font(.lt(24)).monospacedDigit()
            if prev > 0 || now > 0 {
                let d = now - prev
                Text(d == 0 ? "same as last week" : "\(d > 0 ? "+" : "−")\(unit == "%" ? "\(Int(abs(d / max(prev, 1)) * 100))%" : "\(Int(abs(d)))") vs last week")
                    .font(.lt(10)).foregroundStyle(d > 0 ? T.green : T.mute).lineLimit(1).minimumScaleFactor(0.8)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        let t = weeks[0], p = weeks[1]
        NavigationLink(destination: WeeklySummaryView()) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("This week").font(.lt(13)).foregroundStyle(T.mute)
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(T.mute)
                }
                HStack(alignment: .top, spacing: 8) {
                    stat("Workouts", "\(t.sessions)", now: Double(t.sessions), prev: Double(p.sessions))
                    stat("Volume", fmtVolume(t.volume), now: t.volume, prev: p.volume, unit: "%")
                    stat("New PRs", "\(t.prs.count)", now: Double(t.prs.count), prev: Double(p.prs.count))
                }
                if !t.prs.isEmpty {
                    Text("PR  " + t.prs.joined(separator: ", ")).font(.lt(12)).foregroundStyle(T.green).lineLimit(1)
                }
            }
            .padding(16).background(T.card, in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.plain).accessibilityIdentifier("week-card")
    }
}

struct WeeklySummaryView: View {
    @Environment(Store.self) var store

    func range(_ w: Store.WeekSummary) -> String {
        "\(w.start.formatted(.dateTime.month(.abbreviated).day())) – \(w.end.formatted(.dateTime.month(.abbreviated).day()))"
    }

    var body: some View {
        let weeks = store.weekSummaries(count: 12)
        let top = max(1, weeks.map(\.volume).max() ?? 1)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Volume per week").font(.lt(13)).foregroundStyle(T.mute)
                    Chart(Array(weeks.reversed().enumerated()), id: \.offset) { i, w in
                        BarMark(x: .value("Week", w.start, unit: .weekOfYear), y: .value("Volume", w.volume))
                            .foregroundStyle(i == weeks.count - 1 ? T.blue : Color(red: 0.16, green: 0.19, blue: 0.27))
                            .cornerRadius(3)
                    }
                    .chartYScale(domain: 0...(top * 1.1))
                    .chartYAxis(.hidden)
                    .chartXAxis { AxisMarks(values: .stride(by: .weekOfYear, count: 3)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated).day()) } }
                    .frame(height: 130)
                }
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(weeks.enumerated()), id: \.element.id) { i, w in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(range(w)).font(.lt(16, .regular))
                                if i == 0 { Text("This week").font(.lt(11)).foregroundStyle(T.blue) }
                                Spacer()
                            }
                            if w.sessions == 0 {
                                Text("Rest week").font(.lt(13)).foregroundStyle(T.mute)
                            } else {
                                Text("\(w.sessions) workout\(w.sessions == 1 ? "" : "s")  ·  \(fmtVolume(w.volume))  ·  \(w.minutes >= 60 ? "\(w.minutes / 60)h \(w.minutes % 60)m" : "\(w.minutes)m")")
                                    .font(.lt(13)).foregroundStyle(.white.opacity(0.85))
                            }
                            if !w.prs.isEmpty {
                                Text("PR  " + w.prs.joined(separator: ", ")).font(.lt(12)).foregroundStyle(T.green)
                            }
                        }.padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
                        Divider().overlay(T.line)
                    }
                }
            }.padding(20)
        }
        .navigationTitle("Weekly summary").navigationBarTitleDisplayMode(.inline)
    }
}
