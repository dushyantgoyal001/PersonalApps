import SwiftUI
import Charts

struct ExerciseHistorySheet: View {
    @Environment(Store.self) var store
    let name: String
    @State private var metric = 0
    @State private var editingGoal = false
    @State private var goalKg = ""
    @State private var goalReps = ""
    @State private var range = 1          // 0 = 3M, 1 = 6M, 2 = 1Y, 3 = All
    private let days = [90, 182, 365, 0]

    struct Pt { var date: Date; var top: LoggedSet; var volume: Double; var orm: Double; var sets: [LoggedSet]; var pr: Bool }

    /// Every session of this exercise, oldest first. `pr` marks a new best top set.
    var allPoints: [Pt] {
        var best: (kg: Double, reps: Int)?
        return store.workouts.sorted { $0.start < $1.start }.compactMap { w in
            guard let e = w.lift.first(where: { $0.name == name }) else { return nil }
            let sets = store.counted(e)
            guard let top = sets.max(by: { ($0.kg, $0.reps) < ($1.kg, $1.reps) }) else { return nil }
            var pr = false
            if let b = best { pr = top.kg > b.kg || (top.kg == b.kg && top.reps > b.reps) }
            if best == nil || pr { best = (top.kg, top.reps) }
            return Pt(date: w.start, top: top, volume: sets.reduce(0) { $0 + $1.kg * Double($1.reps) },
                      orm: sets.map { est1RM($0.kg, $0.reps) }.max() ?? 0, sets: sets, pr: pr)
        }
    }

    func value(_ p: Pt) -> Double { metric == 0 ? p.top.kg : metric == 1 ? p.orm : p.volume }
    func fmt(_ v: Double) -> String { metric == 2 ? "\(Int(v.rounded()))" : fmtKg((v * 2).rounded() / 2) }

    func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.lt(11)).foregroundStyle(T.mute)
            Text(value).font(.lt(16, .regular)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        let all = allPoints
        let cut = days[range] == 0 ? Date.distantPast : Date().addingTimeInterval(-Double(days[range]) * 86400)
        let pts = all.filter { $0.date >= cut }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(name).font(.lt(20, .regular)).padding(.top, 24)
                goalCard
                Picker("", selection: $metric) {
                    Text("Weight").tag(0); Text("1RM").tag(1); Text("Volume").tag(2)
                }.pickerStyle(.segmented)
                Picker("", selection: $range) {
                    Text("3M").tag(0); Text("6M").tag(1); Text("1Y").tag(2); Text("All").tag(3)
                }.pickerStyle(.segmented)
                if let f = pts.first, let l = pts.last {
                    let best = pts.max { value($0) < value($1) }!
                    let d = value(l) - value(f)
                    HStack(alignment: .top) {
                        stat("Best", metric == 2 ? "\(fmt(value(best)))" : "\(fmt(value(best))) kg")
                        stat("Change", pts.count < 2 ? "—" : "\(d >= 0 ? "+" : "−")\(fmt(abs(d)))")
                        stat("Sessions", "\(pts.count)")
                    }
                }
                if pts.count > 1 {
                    Chart(Array(pts.enumerated()), id: \.offset) { _, p in
                        LineMark(x: .value("Date", p.date), y: .value("v", value(p))).foregroundStyle(T.blue)
                        PointMark(x: .value("Date", p.date), y: .value("v", value(p)))
                            .foregroundStyle(p.pr ? T.green : T.blue).symbolSize(p.pr ? 60 : 25)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 150)
                    HStack(spacing: 6) {
                        Circle().fill(T.green).frame(width: 7, height: 7)
                        Text("New personal best").font(.lt(11)).foregroundStyle(T.mute)
                    }
                }
                if pts.isEmpty { Text("No sessions in this period").font(.lt(14)).foregroundStyle(T.mute) }
                VStack(spacing: 0) {
                    ForEach(Array(pts.reversed().enumerated()), id: \.offset) { _, p in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(p.date.formatted(.dateTime.month(.abbreviated).day().year(.twoDigits))).foregroundStyle(T.mute)
                                if p.pr { Text("PR").font(.lt(10, .regular)).foregroundStyle(T.green) }
                                Spacer()
                                Text("\(fmtKg(p.top.kg)) kg × \(p.top.reps)")
                                Text(metric == 1 ? "1RM \(fmtKg((p.orm * 2).rounded() / 2))" : "vol \(Int(p.volume))")
                                    .font(.lt(12)).foregroundStyle(T.mute).frame(width: 84, alignment: .trailing)
                            }.font(.lt(15, .regular))
                            Text(p.sets.map { "\(fmtKg($0.kg))×\($0.reps)" }.joined(separator: "   ")).font(.lt(11)).foregroundStyle(T.mute)
                        }.padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
                        Divider()
                    }
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 24)
        }
        .background(T.card2.ignoresSafeArea())
        .alert("Goal for \(name)", isPresented: $editingGoal) {
            TextField("Weight (kg)", text: $goalKg).keyboardType(.decimalPad)
            TextField("Reps", text: $goalReps).keyboardType(.numberPad)
            Button("Save") {
                if let kg = Double(goalKg.replacingOccurrences(of: ",", with: ".")), kg > 0 {
                    store.setGoal(name, kg: kg, reps: Int(goalReps) ?? 1)
                }
            }
            if store.goal(for: name) != nil { Button("Remove goal", role: .destructive) { store.clearGoal(name) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Lift this weight for this many reps.") }
    }

    /// Goal for this exercise: target, best so far, progress bar.
    @ViewBuilder var goalCard: some View {
        if let g = store.goal(for: name) {
            let best = store.bestKg(for: name, reps: g.reps)
            let p = min(1, best / max(g.kg, 0.1))
            Button { open(g) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Goal \(fmtKg(g.kg)) kg × \(g.reps)").font(.lt(16, .regular))
                        Spacer()
                        Text(best >= g.kg ? "Reached 🎯" : "\(fmtKg(max(0, g.kg - best))) kg to go")
                            .font(.lt(13)).foregroundStyle(best >= g.kg ? T.green : T.mute)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(T.line)
                            Capsule().fill(best >= g.kg ? T.green : T.blue).frame(width: geo.size.width * p)
                        }
                    }.frame(height: 8)
                    Text("Best at \(g.reps)+ reps: \(best > 0 ? fmtKg(best) + " kg" : "none yet")").font(.lt(12)).foregroundStyle(T.mute)
                }
                .padding(14).background(T.card, in: RoundedRectangle(cornerRadius: 12))
            }.buttonStyle(.plain)
        } else {
            Button { open(nil) } label: {
                Text("+ Set a goal").font(.lt(15, .regular)).frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(T.card, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    func open(_ g: ExerciseGoal?) {
        goalKg = g.map { fmtKg($0.kg) } ?? ""
        goalReps = g.map { String($0.reps) } ?? "1"
        editingGoal = true
    }
}
