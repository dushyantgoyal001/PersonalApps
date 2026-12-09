import SwiftUI

struct HistoryView: View {
    @Environment(Store.self) var store
    @State private var selected: Workout?
    private let cal = Calendar(identifier: .gregorian)

    var months: [Date] {
        let now = cal.dateInterval(of: .month, for: Date())!.start
        return (0..<13).reversed().map { cal.date(byAdding: .month, value: -$0, to: now)! }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    ForEach(["M", "T", "W", "T", "F", "S", "S"], id: \.self) { Text($0).frame(maxWidth: .infinity) }
                }.font(.lt(11, .regular)).foregroundStyle(T.mute).padding(.horizontal, 20).padding(.vertical, 6)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(months, id: \.self) { m in monthView(m) }
                    }.padding(.horizontal, 20).padding(.bottom, 24)
                }.defaultScrollAnchor(.bottom)
            }
            .navigationTitle("History").navigationBarTitleDisplayMode(.large)
            .navigationDestination(item: $selected) { WorkoutDetailView(workout: $0) }
        }
    }

    func monthView(_ m: Date) -> some View {
        let days = cal.range(of: .day, in: .month, for: m)!.count
        let lead = (cal.component(.weekday, from: m) + 5) % 7
        let days7 = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
        let today = cal.startOfDay(for: Date())
        return VStack(alignment: .leading, spacing: 8) {
            Text(m.formatted(.dateTime.month(.wide).year())).font(.lt(17, .regular))
            LazyVGrid(columns: days7, spacing: 6) {
                ForEach(0..<lead, id: \.self) { _ in Color.clear.frame(height: 36) }
                ForEach(1...days, id: \.self) { d in
                    let date = cal.date(byAdding: .day, value: d - 1, to: m)!
                    let w = store.workout(on: date)
                    let isToday = date == today
                    Button { if let w { selected = w } } label: {
                        Text("\(d)").font(.lt(14, .regular)).frame(maxWidth: .infinity).frame(height: 36)
                            .background(w != nil ? T.blue.opacity(0.9) : T.card, in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(date > today ? T.mute.opacity(0.5) : .white)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(isToday ? .white.opacity(0.6) : .clear, lineWidth: 1))
                    }.buttonStyle(.plain).disabled(w == nil)
                }
            }
        }
    }
}

struct WorkoutDetailView: View {
    let workout: Workout

    var body: some View {
        List {
            Text("\(workout.start.formatted(.dateTime.month(.abbreviated).day())) · \(workout.minutes) min · \(Int(workout.volume).formatted()) kg")
                .font(.lt(13)).foregroundStyle(T.mute).listRowBackground(Color.clear)
            ForEach(workout.lift) { e in
                let done = e.sets.filter(\.done)
                if !done.isEmpty {
                    HStack {
                        Text(e.name).font(.lt(16, .regular))
                        if done.contains(where: \.pr) { Text("PR").font(.lt(10, .semibold)).foregroundStyle(T.green) }
                        Spacer()
                        let top = done.max { $0.kg < $1.kg }!
                        Text("\(done.count) × \(top.reps)" + (top.kg > 0 ? " @ \(fmtKg(top.kg)) kg" : ""))
                            .font(.lt(13)).foregroundStyle(T.mute)
                    }.listRowBackground(Color.clear).listRowSeparatorTint(T.line)
                }
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden)
        .navigationTitle(workout.name)
    }
}
