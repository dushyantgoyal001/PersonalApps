import SwiftUI

struct TemplatesView: View {
    @Environment(Store.self) var store
    @Binding var tab: Int
    @State private var path: [String] = []
    @State private var showSettings = false
    @State private var listEdit: EditMode = .inactive
    @State private var deleting: IndexSet?

    var body: some View {
        NavigationStack(path: $path) {
            List {
                ForEach(store.visibleTemplates) { t in
                    NavigationLink(value: t.id) { Text(t.name).font(.lt(17, .regular)).padding(.vertical, 6) }
                        .accessibilityIdentifier("tpl-\(t.name)")
                        .listRowBackground(Color.clear)
                        .listRowSeparatorTint(T.line)
                }
                .onMove { store.moveTemplates(from: $0, to: $1) }
                .onDelete { deleting = $0 }
                Button("+ New Template") { path.append(store.newTemplate()) }
                    .accessibilityIdentifier("new-template")
                    .font(.lt(17, .regular)).padding(.vertical, 6)
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .navigationTitle("Templates")
            .navigationDestination(for: String.self) { TemplateDetailView(id: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(listEdit.isEditing ? "Done" : "Edit") {
                        withAnimation { listEdit = listEdit.isEditing ? .inactive : .active }
                    }.tint(T.mute).accessibilityIdentifier("list-edit")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { tab = 3 } label: { FlameChip(n: store.streak().current) }.tint(.white).accessibilityIdentifier("flame")
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }.tint(T.mute).accessibilityIdentifier("settings")
                }
            }
            .environment(\.editMode, $listEdit)
            .onChange(of: store.active == nil) { _, none in if none { path = [] } }   // back to the home list after a workout
            .confirmationDialog("Delete this template?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let set = deleting { let l = store.visibleTemplates; set.forEach { store.deleteTemplate(l[$0].id) } }
                    deleting = nil
                }
                Button("Cancel", role: .cancel) { deleting = nil }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }
}

struct TemplateDetailView: View {
    @Environment(Store.self) var store
    let id: String
    @State private var draft = Template(id: "", name: "", exercises: [])
    @State private var editMode: EditMode = .inactive
    @State private var picking = false
    @State private var loaded = false
    @State private var statsFor: Name?

    var body: some View {
        VStack(spacing: 0) {
            List {
                if editMode.isEditing && draft.custom {
                    TextField("Name", text: $draft.name).font(.lt(22, .regular))
                        .listRowBackground(Color.clear)
                }
                ForEach($draft.exercises) { $e in
                    if editMode.isEditing {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(e.name).font(.lt(16, .regular))
                            Stepper("\(e.setPlans.count) sets", value: Binding(
                                get: { e.setPlans.count },
                                set: { n in
                                    var p = e.setPlans
                                    while p.count < n { p.append(p.last ?? SetPlan(kg: 0, reps: 10)) }
                                    while p.count > n { p.removeLast() }
                                    e.setPlans = p
                                }), in: 1...10).font(.lt(14))
                            ForEach(e.setPlans.indices, id: \.self) { i in
                                HStack {
                                    Text("\(i + 1)").font(.lt(13)).foregroundStyle(T.mute).frame(width: 18, alignment: .leading)
                                    if !e.timed {
                                        Stepper("\(fmtKg(e.setPlans[i].kg)) kg", value: Binding(
                                            get: { e.setPlans[i].kg },
                                            set: { v in var p = e.setPlans; p[i].kg = max(0, v); e.setPlans = p }), step: 0.5).font(.lt(14))
                                    }
                                    Stepper(e.timed ? "\(e.setPlans[i].reps) sec" : "\(e.setPlans[i].reps) reps", value: Binding(
                                        get: { e.setPlans[i].reps },
                                        set: { v in var p = e.setPlans; p[i].reps = v; e.setPlans = p }), in: 1...600, step: e.timed ? 5 : 1).font(.lt(14))
                                }
                            }
                        }.listRowBackground(T.card)
                    } else {
                        Button { statsFor = Name(id: e.name) } label: {
                            HStack {
                                Text(e.name).font(.lt(16, .regular))
                                Spacer()
                                Image(systemName: "chart.xyaxis.line").font(.system(size: 13)).foregroundStyle(T.mute)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).listRowBackground(Color.clear).listRowSeparatorTint(T.line)
                            .accessibilityIdentifier("ex-\(e.name)")
                    }
                }
                .onMove { draft.exercises.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { draft.exercises.remove(atOffsets: $0) }
                if editMode.isEditing {
                    Button("+ Add exercise") { picking = true }.font(.lt(15)).foregroundStyle(T.mute).accessibilityIdentifier("add-ex")
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain).scrollContentBackground(.hidden)
            if !editMode.isEditing && !draft.exercises.isEmpty {
                Button { store.startWorkout(id) } label: {
                    Text("Start").font(.lt(17, .regular)).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(T.blue, in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(.white)
                }.padding(16).disabled(store.active != nil).opacity(store.active != nil ? 0.4 : 1)
                    .accessibilityIdentifier("start")
            }
        }
        .navigationTitle(draft.name)
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(editMode.isEditing ? "Done" : "Edit") {
                    withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                }.tint(T.mute).accessibilityIdentifier("edit-template")
            }
        }
        .environment(\.editMode, $editMode)
        .sheet(item: $statsFor) { ExerciseHistorySheet(name: $0.id).presentationDetents([.medium, .large]) }
        .sheet(isPresented: $picking) {
            ExercisePicker { name in
                let t = store.templates.flatMap(\.exercises).first { $0.name == name }
                draft.exercises.append(TemplateEx(name: name, sets: 3, reps: t?.reps ?? 10, kg: t?.kg ?? 0, timed: t?.timed ?? false))
            }
        }
        .onAppear { if let t = store.template(id) { draft = t; loaded = true } }
        .onChange(of: draft) { _, new in if loaded { store.update(new) } }
    }
}

struct ExercisePicker: View {
    @Environment(Store.self) var store
    @Environment(\.dismiss) var dismiss
    var pick: (String) -> Void
    @State private var q = ""

    var body: some View {
        NavigationStack {
            List(store.allExerciseNames.filter { q.isEmpty || $0.localizedCaseInsensitiveContains(q) }, id: \.self) { n in
                Button { pick(n); dismiss() } label: { Text(n).font(.lt(16, .regular)).foregroundStyle(.white) }
            }
            .listStyle(.plain)
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always))
            .navigationTitle("Add exercise").navigationBarTitleDisplayMode(.inline)
        }.presentationDetents([.large])
    }
}
