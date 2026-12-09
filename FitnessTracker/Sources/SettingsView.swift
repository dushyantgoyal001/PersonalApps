import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(Store.self) var store
    @Environment(\.dismiss) var dismiss
    @State private var pickFolder = false
    @State private var pickRestore = false
    @State private var pickCSV = false
    @State private var backupURL: URL?
    @State private var csvURL: URL?
    @State private var syncStatus = ""
    @State private var syncOn = Sync.isOn

    func prepare() {
        let tmp = FileManager.default.temporaryDirectory
        if let d = store.backupData() { let u = tmp.appendingPathComponent("fitness-backup.json"); try? d.write(to: u); backupURL = u }
        let c = tmp.appendingPathComponent("fitness-workouts.csv"); try? store.csv().write(to: c, atomically: true, encoding: .utf8); csvURL = c
    }

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            List {
                Button { if syncOn { Sync.turnOff(); syncOn = false; store.syncFolderName = nil } else { pickFolder = true } } label: {
                    row("iCloud sync", syncOn ? (syncStatus.isEmpty ? (store.syncFolderName ?? "On") : syncStatus) : "Off")
                }
                if syncOn {
                    Button { syncStatus = Sync.run(store) } label: { row("Sync now", "") }
                }
                if let u = backupURL {
                    ShareLink(item: u) { row("Back up", store.lastBackup?.formatted(.relative(presentation: .named)) ?? "›") }
                        .simultaneousGesture(TapGesture().onEnded { store.lastBackup = Date() })
                }
                Button { pickRestore = true } label: { row("Restore", "›") }
                if let u = csvURL { ShareLink(item: u) { row("Export CSV", "›") } }
                Button { pickCSV = true } label: { row("Import CSV", "›") }
                Toggle(isOn: $store.restOn) { Text("Rest timer").font(.lt(16, .regular)) + Text("  1 min").font(.lt(12)).foregroundColor(T.mute) }
                Toggle("Haptics", isOn: $store.hapticsOn).font(.lt(16, .regular))
            }
            .listStyle(.plain).navigationTitle("Settings").navigationBarTitleDisplayMode(.large)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() }.tint(T.mute) } }
            .fileImporter(isPresented: $pickFolder, allowedContentTypes: [.folder]) { r in
                if case .success(let url) = r { Sync.setFolder(url); syncOn = true; store.syncFolderName = Sync.folderName; syncStatus = Sync.run(store) }
            }
            .fileImporter(isPresented: $pickRestore, allowedContentTypes: [.json]) { r in
                if case .success(let url) = r {
                    let ok = url.startAccessingSecurityScopedResource(); defer { if ok { url.stopAccessingSecurityScopedResource() } }
                    if let d = try? Data(contentsOf: url), store.restore(d) { store.toast("Restored", good: true) } else { store.toast("Could not restore") }
                }
            }
            .fileImporter(isPresented: $pickCSV, allowedContentTypes: [.commaSeparatedText, .plainText]) { r in
                if case .success(let url) = r {
                    let ok = url.startAccessingSecurityScopedResource(); defer { if ok { url.stopAccessingSecurityScopedResource() } }
                    if let t = try? String(contentsOf: url, encoding: .utf8) {
                        let n = store.importCSV(t)
                        store.toast(n > 0 ? "Added \(n) workouts" : "Nothing new to add", good: n > 0); prepare()
                    } else { store.toast("Could not read file") }
                }
            }
            .onAppear(perform: prepare)
        }
        .presentationDetents([.large])
    }

    func row(_ t: String, _ v: String) -> some View {
        HStack { Text(t).font(.lt(16, .regular)).foregroundStyle(.white); Spacer(); Text(v).font(.lt(13)).foregroundStyle(T.mute) }
    }
}
