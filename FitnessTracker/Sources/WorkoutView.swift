import SwiftUI

struct WorkoutView: View {
    @Environment(Store.self) var store
    @State private var historyFor: String?
    @State private var confirmCancel = false
    @State private var adding = false
    @FocusState private var field: FieldID?

    /// Every weight and reps box on screen, top to bottom.
    func order(_ a: ActiveWorkout) -> [FieldID] {
        let list = a.phase == "stretch" ? a.stretch : a.lift
        return list.enumerated().flatMap { i, e in
            e.sets.indices.flatMap { si in (e.timed ? [] : [FieldID(ex: i, set: si, reps: false)]) + [FieldID(ex: i, set: si, reps: true)] }
        }
    }

    func step(_ d: Int, _ a: ActiveWorkout, _ proxy: ScrollViewProxy) {
        let o = order(a)
        guard let cur = field, let i = o.firstIndex(of: cur) else { return }
        let j = i + d
        guard o.indices.contains(j) else { if d > 0 { field = nil }; return }
        field = o[j]
        let list = a.phase == "stretch" ? a.stretch : a.lift
        if list.indices.contains(o[j].ex) { withAnimation { proxy.scrollTo(list[o[j].ex].id, anchor: .center) } }
    }

    func clock(_ a: ActiveWorkout, _ now: Date) -> String {
        let s = max(0, Int(a.elapsed(at: now)))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    var body: some View {
        if let a = store.active {
            let stretching = a.phase == "stretch"
            VStack(spacing: 0) {
                TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                    let rest = store.restEnd.map { max(0, $0.timeIntervalSince(ctx.date)) }
                    ZStack {
                        Text(clock(a, ctx.date)).font(.lt(20)).monospacedDigit()
                            .foregroundStyle(a.pausedAt == nil ? Color.white : T.mute)
                        HStack {
                            Button { if a.pausedAt == nil { store.pauseWorkout() } else { store.resumeWorkout() } } label: {
                                Label(a.pausedAt == nil ? "Pause" : "Resume", systemImage: a.pausedAt == nil ? "pause.fill" : "play.fill")
                                    .font(.lt(14, .regular)).foregroundStyle(a.pausedAt == nil ? T.blue : T.green)
                                    .padding(.vertical, 8).padding(.trailing, 8)
                            }.accessibilityIdentifier("pause")
                            Spacer()
                            if let r = rest, r > 0 {
                                Text("Rest 0:\(String(format: "%02d", Int(r.rounded(.up))))").font(.lt(13, .regular)).foregroundStyle(T.green).monospacedDigit()
                            }
                        }
                    }
                    .frame(height: 44).padding(.horizontal, 20)
                    .overlay(alignment: .bottomLeading) {
                        if let r = rest, r > 0 {
                            GeometryReader { g in Rectangle().fill(T.blue).frame(width: g.size.width * r / 60, height: 3) }.frame(height: 3)
                        }
                    }
                    .overlay(alignment: .bottom) { Divider() }
                }
                ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        Text(stretching ? "Stretch" : a.name).font(.lt(28, .regular)).padding(.top, 6)
                        if a.pausedAt != nil {
                            Button { store.resumeWorkout() } label: {
                                Label("Workout paused. Tap to resume", systemImage: "play.fill")
                                    .font(.lt(15, .regular)).frame(maxWidth: .infinity).padding(.vertical, 12)
                                    .background(T.green.opacity(0.2), in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(T.green)
                            }
                        }
                        let sec: Sec = stretching ? .stretch : .lift
                        let list = stretching ? a.stretch : a.lift
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, ex in
                            ExerciseBlock(sec: sec, index: i, ex: ex, focus: $field) { historyFor = ex.name }.id(ex.id).disabled(a.pausedAt != nil)
                        }
                        if !stretching {
                            Button("+ Add exercise") { adding = true }.accessibilityIdentifier("add-lift-ex")
                                .font(.lt(14)).foregroundStyle(T.mute).frame(maxWidth: .infinity)
                        }
                        Button {
                            if stretching { store.finishStretching() } else { store.requestFinish() }
                        } label: {
                            Text(stretching ? "Start Workout" : "Finish Workout").font(.lt(17, .regular))
                                .frame(maxWidth: .infinity).padding(.vertical, 14)
                                .background(T.blue, in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(.white)
                        }.padding(.top, 8).accessibilityIdentifier("finish")
                        Button("Cancel workout") { confirmCancel = true }
                            .font(.lt(14)).foregroundStyle(T.mute).frame(maxWidth: .infinity).padding(.bottom, 20)
                    }.padding(.horizontal, 20)
                    .opacity(a.pausedAt == nil ? 1 : 0.45)
                }
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if field != nil {
                        HStack(spacing: 22) {
                            Button { step(-1, a, proxy) } label: { Image(systemName: "chevron.up") }.accessibilityLabel("Previous")
                            Button { step(1, a, proxy) } label: { Image(systemName: "chevron.down") }.accessibilityLabel("Next")
                            Spacer()
                            Button { field = nil } label: { Image(systemName: "checkmark").fontWeight(.semibold) }.accessibilityLabel("Done")
                        }
                        .font(.system(size: 20)).foregroundStyle(.white)
                        .padding(.horizontal, 24).frame(height: 46)
                        .background(T.card2)
                        .overlay(alignment: .top) { Divider() }
                    }
                }
                }
            }
            .sheet(item: Binding(get: { historyFor.map { Name(id: $0) } }, set: { historyFor = $0?.id })) { n in
                ExerciseHistorySheet(name: n.id).presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $adding) { ExercisePicker { store.addExercise($0) } }
            .confirmationDialog("Cancel this workout?", isPresented: $confirmCancel, titleVisibility: .visible) {
                Button("Cancel workout", role: .destructive) { store.cancelWorkout() }
                Button("Keep going", role: .cancel) {}
            }
        }
    }
}

struct Name: Identifiable { var id: String }

struct FieldID: Hashable { var ex: Int; var set: Int; var reps: Bool }

struct ExerciseBlock: View {
    @Environment(Store.self) var store
    let sec: Sec
    let index: Int
    let ex: LoggedEx
    var focus: FocusState<FieldID?>.Binding
    var onName: () -> Void
    @State private var swapping = false
    @State private var noting = false
    @State private var noteText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if sec == .lift {
                HStack {
                    Button(action: onName) {
                        Text(ex.name + " ›").font(.lt(19, .regular)).foregroundStyle(.white)
                    }
                    Spacer()
                    Menu {
                        Button("Move up", systemImage: "arrow.up") { store.moveExercise(index, -1) }
                        Button("Move down", systemImage: "arrow.down") { store.moveExercise(index, 1) }
                        Button("Swap exercise", systemImage: "arrow.left.arrow.right") { swapping = true }
                        Button(ex.note == nil ? "Add note" : "Edit note", systemImage: "note.text") { noteText = ex.note ?? ""; noting = true }
                        Button("Remove", systemImage: "trash", role: .destructive) { store.removeExercise(index) }
                    } label: {
                        Image(systemName: "ellipsis").accessibilityIdentifier("menu-\(index)").font(.system(size: 15)).foregroundStyle(T.mute).frame(width: 32, height: 24)
                    }
                }
                if let g = store.goal(for: ex.name) {
                    let best = store.bestKg(for: ex.name, reps: g.reps)
                    Text("Goal \(fmtKg(g.kg)) kg × \(g.reps) · best \(best > 0 ? fmtKg(best) : "—") kg")
                        .font(.lt(12)).foregroundStyle(best >= g.kg ? T.green : T.mute)
                }
                if let n = ex.note { Text(n).font(.lt(12)).foregroundStyle(T.mute) }
            } else {
                Text(ex.name).font(.lt(17, .regular)).lineLimit(1).foregroundStyle(.white)
            }
            HStack {
                Text("SET").frame(width: 30, alignment: .leading)
                if !ex.timed { Text("LAST").frame(width: 64, alignment: .leading) }
                Text(ex.timed ? "SEC" : "KG").frame(maxWidth: .infinity, alignment: .leading)
                if !ex.timed { Text("REPS").frame(maxWidth: .infinity, alignment: .leading) }
                Spacer().frame(width: 48)
            }.font(.lt(10, .regular)).foregroundStyle(T.mute).tracking(0.5)

            let last = sec == .lift ? store.lastSets(for: ex.name) : nil
            ForEach(Array(ex.sets.enumerated()), id: \.element.id) { si, s in
                let b = store.setBinding(sec, index, si)
                HStack {
                    Text("\(si + 1)").frame(width: 30, alignment: .leading).foregroundStyle(T.mute)
                    if !ex.timed {
                        Group {
                            if s.pr { Text("PR ↑").foregroundStyle(T.green) }
                            else if let l = last { let p = l[min(si, l.count - 1)]; Text("\(fmtKg(p.kg)) × \(p.reps)").foregroundStyle(T.mute) }
                            else { Text("—").foregroundStyle(T.mute) }
                        }.font(.lt(12)).frame(width: 64, alignment: .leading)
                        NumField(value: Binding(get: { b.wrappedValue.kg }, set: { b.wrappedValue.kg = $0 }), decimal: true, id: FieldID(ex: index, set: si, reps: false), focus: focus)
                            .accessibilityIdentifier("kg-\(sec == .lift ? "l" : "s")-\(index)-\(si)")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    NumField(value: Binding(get: { Double(b.wrappedValue.reps) }, set: { b.wrappedValue.reps = Int($0) }), decimal: false, id: FieldID(ex: index, set: si, reps: true), focus: focus)
                        .accessibilityIdentifier("reps-\(sec == .lift ? "l" : "s")-\(index)-\(si)")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button { store.toggle(sec, index, si) } label: {
                        ZStack {
                            Circle().stroke(T.mute, lineWidth: 2).frame(width: 36, height: 36)
                            ZStack {
                                Circle().fill(T.green).frame(width: 36, height: 36)
                                Image(systemName: "checkmark").font(.system(size: 17, weight: .bold)).foregroundStyle(.black)
                            }
                            .scaleEffect(s.done ? 1 : 0.2).opacity(s.done ? 1 : 0)
                            .animation(.spring(response: 0.3, dampingFraction: 0.4), value: s.done)
                        }
                        .frame(width: 48, height: 48).contentShape(Rectangle())
                    }.buttonStyle(.plain).frame(width: 48, height: 48)
                        .accessibilityIdentifier("tick-\(sec == .lift ? "l" : "s")-\(index)-\(si)")
                        .accessibilityLabel(s.done ? "done" : "not done")
                }.font(.lt(18, .regular))
            }
            Button("+ Add set") { store.addSet(sec, index) }
                .font(.lt(12)).foregroundStyle(T.mute).frame(maxWidth: .infinity)
        }
        .padding(16)
        .background(T.card, in: RoundedRectangle(cornerRadius: 14))
        .sheet(isPresented: $swapping) { ExercisePicker { store.swapExercise(index, to: $0) } }
        .alert("Note", isPresented: $noting) {
            TextField("Note", text: $noteText)
            Button("Save") { store.setNote(index, noteText) }
            Button("Cancel", role: .cancel) {}
        }
    }
}

struct NumField: View {
    let value: Binding<Double>
    var decimal: Bool
    let id: FieldID
    var focus: FocusState<FieldID?>.Binding
    @State private var text = ""

    private func shown() -> String { value.wrappedValue == 0 ? "" : fmtKg(value.wrappedValue) }

    var body: some View {
        // Tapping the box clears it so typing replaces the number (10 → 8, not 108).
        // Leaving it empty keeps the old value.
        TextField(shown().isEmpty ? "0" : shown(), text: $text)
            .keyboardType(decimal ? .decimalPad : .numberPad)
            .focused(focus, equals: id)
            .onAppear { text = shown() }
            .onChange(of: text) { _, t in
                let clean = t.replacingOccurrences(of: ",", with: ".")
                if let v = Double(clean) { value.wrappedValue = v }
            }
            .onChange(of: focus.wrappedValue) { old, new in
                if new == id { text = "" } else if old == id { text = shown() }
            }
    }
}
