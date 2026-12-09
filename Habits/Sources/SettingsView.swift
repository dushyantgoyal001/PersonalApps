import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @AppStorage("weekStart") private var weekStart = 2
    @AppStorage("appLock") private var appLock = false

    @State private var exportDoc: ExportDocument?
    @State private var exportType: UTType = .json
    @State private var exportName = "habits-backup"
    @State private var showExport = false
    @State private var showRestorePicker = false
    @State private var showHabitShare = false
    @AppStorage("notifOn", store: AppData.defaults) private var notifOn = false
    @AppStorage("notifMorning", store: AppData.defaults) private var notifMorning = true
    @AppStorage("notifMorningMin", store: AppData.defaults) private var morningMin = 8 * 60
    @AppStorage("notifEvening", store: AppData.defaults) private var notifEvening = true
    @AppStorage("notifEveningMin", store: AppData.defaults) private var eveningMin = 20 * 60 + 30
    @AppStorage("notifHabit", store: AppData.defaults) private var notifHabit = true
    @AppStorage("notifWeekly", store: AppData.defaults) private var notifWeekly = true
    @State private var pendingRestore: BackupFile?
    @State private var message: String?
    @State private var showFolderPicker = false
    @State private var syncOn = SyncService.isEnabled
    @State private var syncStatus = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Week starts on", selection: $weekStart) {
                        Text("Monday").tag(2)
                        Text("Sunday").tag(1)
                    }
                }
                Section {
                    Toggle("Reminders", isOn: Binding(get: { notifOn }, set: { on in
                        if on {
                            Task {
                                let ok = await NotificationScheduler.requestAuthorization()
                                notifOn = ok
                                if !ok { message = "Notifications are off for this app. Turn them on in iPhone Settings." }
                                NotificationScheduler.rebuild(context)
                            }
                        } else {
                            notifOn = false
                            NotificationScheduler.rebuild(context)
                        }
                    }))
                    if notifOn {
                        Toggle("Morning: today's focus", isOn: $notifMorning)
                        if notifMorning { timeRow("Morning at", $morningMin) }
                        Toggle("Habit reminders", isOn: $notifHabit)
                        Toggle("Evening: what's left", isOn: $notifEvening)
                        if notifEvening { timeRow("Evening at", $eveningMin) }
                        Toggle("Sunday weekly review", isOn: $notifWeekly)
                    }
                } header: {
                    Text("Notifications")
                } footer: {
                    Text("At most 3 or 4 a day. Nothing is sent for habits you already did. Set a reminder time on each habit.")
                }
                .onChange(of: notifMorning) { _, _ in NotificationScheduler.rebuild(context) }
                .onChange(of: morningMin) { _, _ in NotificationScheduler.rebuild(context) }
                .onChange(of: notifEvening) { _, _ in NotificationScheduler.rebuild(context) }
                .onChange(of: eveningMin) { _, _ in NotificationScheduler.rebuild(context) }
                .onChange(of: notifHabit) { _, _ in NotificationScheduler.rebuild(context) }
                .onChange(of: notifWeekly) { _, _ in NotificationScheduler.rebuild(context) }
                Section {
                    Toggle("App lock", isOn: $appLock)
                } footer: {
                    Text("Asks for Face ID or your passcode when you open the app.")
                }
                Section {
                    Button("Add my habits") {
                        let n = StarterHabits.add(to: context)
                        message = n == 0 ? "Your habits are already here." : "Added \(n) habits."
                    }
                } footer: {
                    Text("Adds your starting list. Habits you already have are skipped.")
                }
                Section {
                    if syncOn {
                        Button("Sync now") { syncStatus = SyncService.sync(context) }
                        if !syncStatus.isEmpty {
                            Text(syncStatus).font(.caption).foregroundStyle(Theme.mute)
                        } else if let last = SyncService.lastSync {
                            Text("Last synced " + last.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(Theme.mute)
                        }
                        Button("Stop syncing", role: .destructive) {
                            SyncService.stop()
                            syncOn = false
                            syncStatus = ""
                        }
                    } else {
                        Button("Choose sync folder") { showFolderPicker = true }
                            .fileImporter(isPresented: $showFolderPicker, allowedContentTypes: [.folder]) { result in
                                switch result {
                                case .failure(let error):
                                    message = "Could not open the folder: \(error.localizedDescription)"
                                case .success(let url):
                                    do {
                                        try SyncService.choose(folder: url)
                                        syncOn = true
                                        syncStatus = SyncService.sync(context)
                                    } catch {
                                        message = "Could not use that folder."
                                    }
                                }
                            }
                    }
                } header: {
                    Text("Sync")
                } footer: {
                    Text("Pick the same folder in iCloud Drive on both devices. It syncs when you open or leave the app.")
                }
                Section {
                    Button("Back up") {
                        do {
                            exportDoc = ExportDocument(data: try BackupFile.capture(context).encoded())
                            exportType = .json
                            exportName = "habits-backup"
                            showExport = true
                        } catch {
                            message = "Could not create the backup."
                        }
                    }
                    Button("Import HabitShare CSV") { showHabitShare = true }
                        .fileImporter(isPresented: $showHabitShare, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
                            switch result {
                            case .failure(let error):
                                message = "Could not open the file: \(error.localizedDescription)"
                            case .success(let url):
                                let scoped = url.startAccessingSecurityScopedResource()
                                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                                if let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) {
                                    let r = HabitShareImport.run(csv: text, into: context)
                                    message = "Imported \(r.ticks) ticks and \(r.crosses) X marks. New habits: \(r.habitsAdded)."
                                } else {
                                    message = "Could not read that file."
                                }
                            }
                        }
                    Button("Restore from backup") { showRestorePicker = true }
                        .fileImporter(isPresented: $showRestorePicker, allowedContentTypes: [.json]) { result in
                            switch result {
                            case .failure(let error):
                                message = "Could not open the file: \(error.localizedDescription)"
                            case .success(let url):
                                let scoped = url.startAccessingSecurityScopedResource()
                                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                                if let data = try? Data(contentsOf: url), let file = try? BackupFile.decode(data) {
                                    pendingRestore = file
                                } else {
                                    message = "That file is not a Habits backup."
                                }
                            }
                        }
                    #if os(macOS)
                    Button("Export for AI") {
                        exportDoc = ExportDocument(data: Data(AIExport.markdown(context).utf8))
                        exportType = .plainText
                        exportName = "habits-for-ai"
                        showExport = true
                    }
                    #endif
                    Button("Export CSV") {
                        exportDoc = ExportDocument(data: Data(BackupFile.capture(context).csv().utf8))
                        exportType = .commaSeparatedText
                        exportName = "habits"
                        showExport = true
                    }
                } header: {
                    Text("Data")
                } footer: {
                    Text("Restore replaces everything on this device with the backup.")
                }
                Section {
                    LabeledContent("Version", value: "1.4")
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("Settings")
            .fileExporter(isPresented: $showExport, document: exportDoc, contentTypes: [exportType],
                          defaultFilename: exportName) { result in
                switch result {
                case .success: message = "Saved."
                case .failure(let error): message = "Could not save: \(error.localizedDescription)"
                }
            }
            .confirmationDialog("Replace everything on this device?",
                                isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
                                titleVisibility: .visible) {
                Button("Restore", role: .destructive) {
                    if let file = pendingRestore {
                        do {
                            try file.restore(into: context)
                            message = "Restored \(file.habits.count) habits."
                        } catch {
                            message = "Restore failed."
                        }
                    }
                    pendingRestore = nil
                }
            } message: {
                Text("\(pendingRestore?.habits.count ?? 0) habits will replace what you have now.")
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private func timeRow(_ title: String, _ minutes: Binding<Int>) -> some View {
        DatePicker(title, selection: Binding(
            get: { Calendar.current.date(from: DateComponents(hour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60)) ?? .now },
            set: { d in
                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                minutes.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            }), displayedComponents: .hourAndMinute)
    }
}
