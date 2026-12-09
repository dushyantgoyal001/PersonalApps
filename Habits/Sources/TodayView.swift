import SwiftUI
import SwiftData
#if os(iOS)
import AudioToolbox
#else
import AppKit
#endif

struct Toast: Identifiable {
    let id = UUID()
    let message: String
    var detail: String? = nil
    let undo: @MainActor () -> Void
}

private struct TodayRow: Identifiable {
    let habit: Habit
    let status: PeriodStatus
    let count: Int
    let streak: StreakInfo
    let crossed: Bool
    let skipped: Bool
    let skipReason: String
    let minimal: Bool
    let week: (done: Int, total: Int)?
    let fresh: Bool
    var id: PersistentIdentifier { habit.persistentModelID }
}

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]
    @AppStorage("weekStart") private var weekStart = 2

    @State private var daysAgo = 0
    @State private var toast: Toast?
    @State private var showComplete = false
    @State private var showAdd = false
    @State private var trendHabit: Habit?
    @State private var showMore = false
    @State private var showReview = false
    @AppStorage("focusOnlyTop3", store: AppData.defaults) private var focusOnly = false
    @State private var completeCount = 0

    var body: some View {
        let engine = HabitEngine.make(weekStart: weekStart)
        let today = engine.calendar.startOfDay(for: .now)
        let selected = engine.calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today
        let rows = makeRows(engine: engine, today: today, selected: selected)

        ZStack(alignment: .bottom) {
            Theme.bg.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header(engine: engine, today: today, selected: selected, rows: rows)
                    ExpiryTimerView()
                    weekStrip(engine: engine, today: today)
                        .padding(.bottom, 8)

                    if rows.isEmpty {
                        emptyState(hasHabits: !habits.filter { !$0.archived }.isEmpty)
                    } else {
                        let focusIDs = Set(engine.focusHabits(habits, today: selected).map(\.persistentModelID))
                        let focusRows = ordered(rows.filter { focusIDs.contains($0.id) })
                        let moreRows = rows.filter { !focusIDs.contains($0.id) }

                        SectionLabel(text: daysAgo == 0 ? "Today's focus" : "Focus").padding(.top, 8).padding(.bottom, 2)
                        ForEach(focusRows) { row in
                            rowView(row, engine: engine, today: today, selected: selected)
                            Divider().overlay(Theme.line)
                        }

                        if !moreRows.isEmpty && !focusOnly {
                            Button {
                                withAnimation { showMore.toggle() }
                            } label: {
                                HStack {
                                    Text("More (\(moreRows.filter { !isDone($0.status) }.count) open)")
                                        .foregroundStyle(Theme.mute)
                                    Spacer()
                                    Image(systemName: showMore ? "chevron.up" : "chevron.down")
                                        .foregroundStyle(Theme.mute)
                                }
                                .font(.system(size: 14))
                                .padding(.vertical, 16)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if showMore {
                                ForEach(HabitType.allCases) { type in
                                    let group = ordered(moreRows.filter { $0.habit.type == type })
                                    if !group.isEmpty {
                                        SectionLabel(text: type.title).padding(.top, 12).padding(.bottom, 2)
                                        ForEach(group) { row in
                                            rowView(row, engine: engine, today: today, selected: selected)
                                            Divider().overlay(Theme.line)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Spacer().frame(height: 120)
                }
                .padding(.horizontal, 20)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }

            Button { showAdd = true } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(Theme.bg)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(Theme.ink))
            }
            .buttonStyle(.plain)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 24)

            if let toast {
                ToastView(toast: toast) {
                    toast.undo()
                    self.toast = nil
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 84)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: toast.id) {
                    try? await Task.sleep(for: .seconds(4))
                    withAnimation { self.toast = nil }
                }
            }

            if showComplete {
                DayCompleteView { withAnimation { showComplete = false } }
                    .transition(.opacity)
                    .task {
                        try? await Task.sleep(for: .seconds(3.5))
                        withAnimation { showComplete = false }
                    }
            }
        }
        .sheet(isPresented: $showAdd) { AddEditHabitView(habit: nil) }
        .sheet(item: $trendHabit) { HabitTrendSheet(habit: $0) }
        .sheet(isPresented: $showReview) { WeeklyReviewView() }
        .sensoryFeedback(.success, trigger: completeCount)
        .animation(.easeInOut(duration: 0.2), value: toast?.id)
        .animation(.easeInOut(duration: 0.3), value: rows.map { "\($0.status)\($0.crossed)\($0.skipped)" })
    }

    // MARK: Pieces

    private func isDone(_ s: PeriodStatus) -> Bool { s == .met || s == .exception }

    private func header(engine: HabitEngine, today: Date, selected: Date, rows: [TodayRow]) -> some View {
        let done = rows.filter { isDone($0.status) }.count
        return VStack(alignment: .leading, spacing: 4) {
            Text(selected.formatted(.dateTime.weekday(.wide)))
                .font(.serif(34))
                .foregroundStyle(Theme.ink)
            HStack {
                Text(daysAgo == 1 ? "Yesterday · \(selected.formatted(.dateTime.day().month(.wide)))"
                                  : "\(selected.formatted(.dateTime.day().month(.wide))) · \(done) of \(rows.count) done")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mute)
                Spacer()
                Button { showReview = true } label: {
                    Label("Week", systemImage: "chart.line.uptrend.xyaxis")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.mute)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 24)
        .padding(.bottom, 16)
    }

    private func weekStrip(engine: HabitEngine, today: Date) -> some View {
        let snaps = habits.filter { !$0.archived }.map { $0.snapshot(calendar: engine.calendar) }
        return HStack {
            ForEach((0...6).reversed(), id: \.self) { offset in
                let day = engine.calendar.date(byAdding: .day, value: -offset, to: today) ?? today
                let complete = engine.isDayComplete(snaps, day: day, today: today)
                let isSelected = offset == daysAgo
                let tappable = offset <= 1
                Button {
                    withAnimation { daysAgo = offset }
                } label: {
                    ZStack {
                        if complete {
                            Circle().fill(Theme.done)
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Theme.bg)
                        } else {
                            Circle().stroke(isSelected ? Theme.ink : Theme.line, lineWidth: 1)
                            Text(day.formatted(.dateTime.weekday(.narrow)))
                                .font(.system(size: 10))
                                .foregroundStyle(isSelected ? Theme.ink : Theme.mute)
                        }
                    }
                    .frame(width: 28, height: 28)
                    .overlay {
                        if isSelected && complete {
                            Circle().stroke(Theme.ink, lineWidth: 1.5).padding(-3)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(!tappable)
                .opacity(tappable || complete ? 1 : 0.7)
                if offset != 0 { Spacer() }
            }
        }
    }

    private func ordered(_ rows: [TodayRow]) -> [TodayRow] {
        rows.enumerated().sorted { a, b in
            let da = isDone(a.element.status) || a.element.crossed || a.element.skipped
            let db = isDone(b.element.status) || b.element.crossed || b.element.skipped
            return da == db ? a.offset < b.offset : !da
        }.map(\.element)
    }

    private func subtitle(_ row: TodayRow) -> String? {
        var parts: [String] = []
        let h = row.habit
        if h.anchor != .none { parts.append(h.anchor.title) }
        if row.skipped {
            parts.append("Skipped")
            parts.append("Next chance: tomorrow")
        } else if row.crossed {
            parts.append("Next chance: tomorrow")
        } else if row.minimal {
            parts.append("Small version done")
        } else if row.fresh {
            parts.append("Fresh start today")
        } else if row.status == .pending, !h.minimumText.isEmpty {
            parts.append("Small: \(h.minimumText)")
        }
        if let w = row.week { parts.append("\(w.done) of \(w.total) this week") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func rowView(_ row: TodayRow, engine: HabitEngine, today: Date, selected: Date) -> some View {
        let h = row.habit
        let fraction = h.goal > 1 ? Double(row.count) / Double(h.goal) : 0
        let actions = HabitActions(context: context, engine: engine)
        return HStack(spacing: 14) {
            Button {
                tap(row, engine: engine, today: today, selected: selected)
            } label: {
                CheckCircle(status: row.status, fraction: fraction,
                            crossed: row.crossed && row.status != .met,
                            minimal: row.minimal, skipped: row.skipped)
            }
            .buttonStyle(.plain)
            .disabled(row.status == .exception)

            Button { trendHabit = h } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(h.name)
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.ink)
                    if let sub = subtitle(row) {
                        Text(sub)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.mute)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if row.streak.current >= 3 {
                FlameBadge(count: row.streak.current, unit: h.type.unit, ice: row.streak.isIce)
            }

            Menu {
                if h.type == .daily {
                    if !h.minimumText.isEmpty, !row.minimal, row.status != .met {
                        Button("Small version: \(h.minimumText)", systemImage: "checkmark.circle") {
                            withAnimation(.easeInOut(duration: 0.3)) { actions.setMinimal(h, on: selected) }
                        }
                    }
                    if row.skipped {
                        Button("Clear skip", systemImage: "arrow.uturn.backward") {
                            withAnimation { actions.setSkipped(h, on: selected, skipped: false) }
                        }
                    } else {
                        Button("Skip today", systemImage: "forward") {
                            withAnimation(.easeInOut(duration: 0.3)) {
                                actions.setSkipped(h, on: selected, skipped: true)
                            }
                        }
                    }
                    if row.crossed {
                        Button("Clear X", systemImage: "arrow.uturn.backward") {
                            withAnimation { actions.setCrossed(h, on: selected, to: false) }
                        }
                    } else {
                        Button("Mark as missed (X)", systemImage: "xmark") {
                            withAnimation(.easeInOut(duration: 0.3)) { actions.setCrossed(h, on: selected, to: true) }
                        }
                    }
                }
                Button(h.isPriority ? "Unpin from focus" : "Pin to today's focus",
                       systemImage: h.isPriority ? "pin.slash" : "pin") {
                    withAnimation { actions.togglePriority(h) }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.mute)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
        }
        .padding(.vertical, 12)
    }

    private func emptyState(hasHabits: Bool) -> some View {
        VStack(spacing: 10) {
            Text(hasHabits ? "Nothing due today" : "No habits yet")
                .font(.serif(22))
                .foregroundStyle(Theme.ink)
            Text(hasHabits ? "Paused habits are hidden." : "Tap + to add your first one.")
                .foregroundStyle(Theme.mute)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }

    // MARK: Logic

    private func makeRows(engine: HabitEngine, today: Date, selected: Date) -> [TodayRow] {
        let cal = engine.calendar
        let before = cal.date(byAdding: .day, value: -1, to: selected) ?? selected
        return habits.compactMap { h -> TodayRow? in
            guard !h.archived, cal.startOfDay(for: h.createdAt) <= selected else { return nil }
            let s = h.snapshot(calendar: cal)
            if engine.isPaused(s, on: selected) { return nil }
            let p = engine.periodStart(selected, s.type)
            let daily = s.type == .daily
            let status = engine.status(s, period: p, today: today)
            let ci = h.checkIns.first { cal.isDate($0.date, inSameDayAs: selected) }
            let yesterdayMissed = daily && cal.startOfDay(for: h.createdAt) <= before
                && engine.status(s, period: before, today: today) == .missed
            return TodayRow(habit: h,
                            status: status,
                            count: engine.count(s, inPeriod: p),
                            streak: engine.streak(s, today: today),
                            crossed: daily && s.crossed.contains(p),
                            skipped: daily && s.skipped.contains(p),
                            skipReason: ci?.skipReason ?? "",
                            minimal: daily && (ci?.minimal ?? false) && (ci?.count ?? 0) > 0,
                            week: daily ? engine.weekProgress(s, containing: selected, today: today) : nil,
                            fresh: yesterdayMissed && status == .pending)
        }
    }

    private func dayComplete(engine: HabitEngine, today: Date, selected: Date) -> Bool {
        let snaps = habits.filter { !$0.archived }.map { $0.snapshot(calendar: engine.calendar) }
        return engine.isDayComplete(snaps, day: selected, today: today)
    }

    private static func playClick() {
        #if os(iOS)
        AudioServicesPlaySystemSound(1104)
        #else
        NSSound(named: "Tink")?.play()
        #endif
    }

    private func tap(_ row: TodayRow, engine: HabitEngine, today: Date, selected: Date) {
        let actions = HabitActions(context: context, engine: engine)
        let habit = row.habit
        let wasComplete = dayComplete(engine: engine, today: today, selected: selected)
        let result = withAnimation(.easeInOut(duration: 0.3)) { actions.tap(habit, on: selected) }
        if result.new > result.previous { Self.playClick() }
        let nowComplete = dayComplete(engine: engine, today: today, selected: selected)

        if nowComplete && !wasComplete && result.new > result.previous {
            completeCount += 1
            withAnimation { showComplete = true; toast = nil }
            return
        }
    }
}

struct ToastView: View {
    var toast: Toast
    var onUndo: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(toast.message)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.ink)
                if let detail = toast.detail {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(detail.hasPrefix("Lagging") ? Theme.warn : Theme.done)
                }
            }
            Spacer()
            Button("Undo", action: onUndo)
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.ink)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: 420)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.surface2))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
        .shadow(color: .black.opacity(0.5), radius: 12, y: 6)
    }
}

struct DayCompleteView: View {
    var onClose: () -> Void
    @State private var progress = 0.0

    var body: some View {
        ZStack {
            Theme.bg.opacity(0.98).ignoresSafeArea()
            VStack(spacing: 16) {
                ZStack {
                    Circle().stroke(Theme.line, lineWidth: 2)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(Theme.flame, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "checkmark")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(Theme.flame)
                        .opacity(progress)
                }
                .frame(width: 88, height: 88)
                .shadow(color: Theme.flame.opacity(0.35 * progress), radius: 24)
                .padding(.bottom, 8)

                Text("Day complete")
                    .font(.serif(30))
                    .foregroundStyle(Theme.ink)
                Text("Everything done, as planned.")
                    .foregroundStyle(Theme.mute)

                Button("Close", action: onClose)
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.mute)
                    .padding(.horizontal, 40)
                    .padding(.vertical, 12)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
                    .padding(.top, 24)
            }
        }
        .onAppear { withAnimation(.easeOut(duration: 0.9)) { progress = 1 } }
    }
}
