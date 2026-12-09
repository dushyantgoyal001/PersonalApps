import Foundation

/// Folder sync, same idea as the habits app: each device writes its own file
/// in a folder you pick in iCloud Drive, and reads the files from other devices.
enum Sync {
    static let key = "ft-sync-bookmark"
    static var deviceID: String {
        if let v = UserDefaults.standard.string(forKey: "ft-device") { return v }
        let v = String(UUID().uuidString.prefix(8)); UserDefaults.standard.set(v, forKey: "ft-device"); return v
    }
    static var isOn: Bool { UserDefaults.standard.data(forKey: key) != nil }

    static var folder: URL? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        var stale = false
        return try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale)
    }
    static var folderName: String? { folder?.lastPathComponent }

    static func setFolder(_ url: URL) {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        if let b = try? url.bookmarkData() { UserDefaults.standard.set(b, forKey: key) }
    }
    static func turnOff() { UserDefaults.standard.removeObject(forKey: key) }

    @MainActor
    @discardableResult
    static func run(_ store: Store) -> String {
        guard let url = folder else { return "Off" }
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        let mine = "fitness-iphone-\(deviceID).json"
        var merged = 0
        let items = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
        for item in items {
            var file = item
            let name = item.lastPathComponent
            if name.hasPrefix(".fitness-") && name.hasSuffix(".icloud") {
                try? fm.startDownloadingUbiquitousItem(at: item)
                file = url.appendingPathComponent(String(name.dropFirst().dropLast(7)))
                continue
            }
            guard name.hasPrefix("fitness-"), name.hasSuffix(".json"), name != mine else { continue }
            var err: NSError?
            var data: Data?
            NSFileCoordinator().coordinate(readingItemAt: file, options: [], error: &err) { u in data = try? Data(contentsOf: u) }
            if let data, let s = try? Store.decoder.decode(Snapshot.self, from: data) { store.merge(s); merged += 1 }
        }
        if let data = store.backupData() {
            var err: NSError?
            NSFileCoordinator().coordinate(writingItemAt: url.appendingPathComponent(mine), options: .forReplacing, error: &err) { u in
                try? data.write(to: u, options: .atomic)
            }
        }
        return merged > 0 ? "Synced" : "Up to date"
    }
}
