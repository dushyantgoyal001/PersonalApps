import Foundation
import SwiftData

/// One database for the app, its widgets, Siri and Shortcuts.
enum AppData {
    #if os(iOS)
    static let appGroup = "group.com.dushyant.habits"
    #else
    static let appGroup = "7FMH4D5K3D.com.dushyant.habits"
    #endif
    static let schema = Schema([Habit.self, CheckIn.self, ExceptionMark.self, Pause.self])

    static let container: ModelContainer = {
        let inMemory = CommandLine.arguments.contains("-demo")
        let config: ModelConfiguration
        if !inMemory, let url = sharedStoreURL() {
            config = ModelConfiguration(schema: schema, url: url)
        } else {
            config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        }
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Could not open the database: \(error)")
        }
    }()

    /// Settings shared with widgets and Focus filters.
    static var defaults: UserDefaults { UserDefaults(suiteName: appGroup) ?? .standard }

    static var weekStart: Int {
        (UserDefaults.standard.object(forKey: "weekStart") as? Int) ?? 2
    }

    /// The database lives in the app group so widgets can read it.
    /// The first launch copies the old database over. The old files stay as a spare copy.
    private static func sharedStoreURL() -> URL? {
        let fm = FileManager.default
        guard let group = fm.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else { return nil }
        let dir = group.appending(path: "Library/Application Support", directoryHint: .isDirectory)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let new = dir.appending(path: "habits.store")

        if !fm.fileExists(atPath: new.path) {
            let old = URL.applicationSupportDirectory.appending(path: "default.store")
            if fm.fileExists(atPath: old.path) {
                for suffix in ["", "-wal", "-shm"] {
                    let from = URL(fileURLWithPath: old.path + suffix)
                    let to = URL(fileURLWithPath: new.path + suffix)
                    if fm.fileExists(atPath: from.path) { try? fm.copyItem(at: from, to: to) }
                }
            }
        }
        return new
    }
}
