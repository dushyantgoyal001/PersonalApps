import Foundation
import SwiftData

/// Everything a device knows, in a form the other device can merge.
struct SyncFile: Codable {
    struct C: Codable { var date: Date; var count: Int; var crossed: Bool?; var minimal: Bool?; var skipped: Bool?; var skipReason: String?; var updatedAt: Date }
    struct E: Codable { var date: Date; var removed: Bool; var updatedAt: Date }
    struct P: Codable { var start: Date; var end: Date?; var removed: Bool; var updatedAt: Date }
    struct H: Codable {
        var id: UUID
        var name: String
        var type: String
        var goal: Int
        var maxExceptionsPerMonth: Int
        var targetAttendance: Int
        var totalGoal: Int?
        var minimumText: String?
        var isPriority: Bool?
        var stackAnchor: String?
        var reminderMinutes: Int?
        var sortOrder: Int
        var createdAt: Date
        var archived: Bool
        var updatedAt: Date
        var checkIns: [C]
        var exceptions: [E]
        var pauses: [P]
    }

    var device: String
    var written: Date
    var habits: [H]
    var tombstones: [String: Date]

    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }
    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }
}

/// Sync through a folder you pick in iCloud Drive. Each device writes its own file and reads the others'.
@MainActor
enum SyncService {
    private static let bookmarkKey = "syncFolderBookmark"
    private static let deviceKey = "syncDeviceID"
    private static let lastKey = "syncLast"

    static var isEnabled: Bool { UserDefaults.standard.data(forKey: bookmarkKey) != nil }
    static var lastSync: Date? { UserDefaults.standard.object(forKey: lastKey) as? Date }

    private static var deviceID: String {
        if let id = UserDefaults.standard.string(forKey: deviceKey) { return id }
        let id = String(UUID().uuidString.prefix(8)).lowercased()
        UserDefaults.standard.set(id, forKey: deviceKey)
        return id
    }

    private static var fileName: String {
        #if os(macOS)
        "habits-sync-mac-\(deviceID).json"
        #else
        "habits-sync-iphone-\(deviceID).json"
        #endif
    }

    // MARK: Folder

    /// Call with the URL from the folder picker.
    static func choose(folder url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        #if os(macOS)
        let data = try url.bookmarkData(options: [.withSecurityScope])
        #else
        let data = try url.bookmarkData()
        #endif
        UserDefaults.standard.set(data, forKey: bookmarkKey)
    }

    static func stop() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        UserDefaults.standard.removeObject(forKey: lastKey)
    }

    // MARK: Run

    /// Reads the other devices' files, merges them, then writes this device's file. Returns a short status.
    @discardableResult
    static func sync(_ context: ModelContext) -> String {
        guard let bookmark = UserDefaults.standard.data(forKey: bookmarkKey) else { return "Sync is off." }
        var stale = false
        #if os(macOS)
        let options: URL.BookmarkResolutionOptions = [.withSecurityScope]
        #else
        let options: URL.BookmarkResolutionOptions = []
        #endif
        guard let dir = try? URL(resolvingBookmarkData: bookmark, options: options, relativeTo: nil, bookmarkDataIsStale: &stale) else {
            return "Could not open the sync folder. Choose it again."
        }
        let scoped = dir.startAccessingSecurityScopedResource()
        defer { if scoped { dir.stopAccessingSecurityScopedResource() } }

        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        var waiting = 0
        for name in names {
            // iCloud shows files that are not downloaded yet as ".name.icloud".
            if name.hasPrefix(".habits-sync-") && name.hasSuffix(".icloud") {
                let real = String(name.dropFirst().dropLast(".icloud".count))
                if real != fileName {
                    try? fm.startDownloadingUbiquitousItem(at: dir.appending(path: real))
                    waiting += 1
                }
                continue
            }
            guard name.hasPrefix("habits-sync-"), name.hasSuffix(".json"), name != fileName else { continue }
            let url = dir.appending(path: name)
            var data: Data?
            var coordError: NSError?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordError) { u in
                data = try? Data(contentsOf: u)
            }
            if let data, let remote = try? SyncFile.decoder().decode(SyncFile.self, from: data) {
                merge(remote, into: context)
            }
        }

        let mine = capture(context)
        guard let out = try? SyncFile.encoder().encode(mine) else { return "Could not write the sync file." }
        let target = dir.appending(path: fileName)
        var writeError: NSError?
        var wrote = false
        NSFileCoordinator().coordinate(writingItemAt: target, options: .forReplacing, error: &writeError) { u in
            wrote = (try? out.write(to: u, options: .atomic)) != nil
        }
        guard wrote else { return "Could not write the sync file." }

        UserDefaults.standard.set(Date(), forKey: lastKey)
        return waiting > 0 ? "Synced. Waiting for iCloud to download the other device's file." : "Synced."
    }

    // MARK: Capture

    private static func capture(_ context: ModelContext) -> SyncFile {
        let habits = (try? context.fetch(FetchDescriptor<Habit>())) ?? []
        return SyncFile(
            device: deviceID, written: Date(),
            habits: habits.map { h in
                SyncFile.H(id: h.id, name: h.name, type: h.typeRaw, goal: h.goal,
                           maxExceptionsPerMonth: h.maxExceptionsPerMonth, targetAttendance: h.targetAttendance, totalGoal: h.totalGoal, minimumText: h.minimumText, isPriority: h.isPriority,
                           stackAnchor: h.stackAnchorRaw, reminderMinutes: h.reminderMinutes,
                           sortOrder: h.sortOrder, createdAt: h.createdAt, archived: h.archived, updatedAt: h.updatedAt,
                           checkIns: h.checkIns.map { .init(date: $0.date, count: $0.count, crossed: $0.crossed, minimal: $0.minimal, skipped: $0.skipped, skipReason: $0.skipReason, updatedAt: $0.updatedAt) },
                           exceptions: h.exceptions.map { .init(date: $0.date, removed: $0.removed, updatedAt: $0.updatedAt) },
                           pauses: h.pauses.map { .init(start: $0.start, end: $0.end, removed: $0.removed, updatedAt: $0.updatedAt) })
            },
            tombstones: SyncTombstones.all())
    }

    // MARK: Merge (newest change wins, record by record)

    private static func merge(_ remote: SyncFile, into context: ModelContext) {
        var tombs = SyncTombstones.all()
        for (k, d) in remote.tombstones where d > (tombs[k] ?? .distantPast) { tombs[k] = d }
        SyncTombstones.save(tombs)

        var local = (try? context.fetch(FetchDescriptor<Habit>())) ?? []
        for h in local {
            if let d = tombs[h.id.uuidString], d >= h.updatedAt { context.delete(h) }
        }
        local = (try? context.fetch(FetchDescriptor<Habit>())) ?? []
        let remoteIDs = Set(remote.habits.map(\.id))

        for rh in remote.habits {
            if let d = tombs[rh.id.uuidString], d >= rh.updatedAt { continue }

            var target = local.first { $0.id == rh.id }
            if target == nil {
                // The same habit made on both devices: line the ids up. Both sides keep the smaller one.
                if let same = local.first(where: {
                    !remoteIDs.contains($0.id) && $0.typeRaw == rh.type && $0.name.lowercased() == rh.name.lowercased()
                }) {
                    if rh.id.uuidString < same.id.uuidString { same.id = rh.id }
                    target = same
                }
            }
            let habit: Habit
            if let target {
                habit = target
                if rh.updatedAt > habit.updatedAt {
                    habit.name = rh.name
                    habit.typeRaw = rh.type
                    habit.goal = rh.goal
                    habit.maxExceptionsPerMonth = rh.maxExceptionsPerMonth
                    habit.targetAttendance = rh.targetAttendance
                    habit.totalGoal = rh.totalGoal ?? 0
                    habit.minimumText = rh.minimumText ?? habit.minimumText
                    habit.isPriority = rh.isPriority ?? habit.isPriority
                    habit.stackAnchorRaw = rh.stackAnchor ?? habit.stackAnchorRaw
                    habit.reminderMinutes = rh.reminderMinutes ?? habit.reminderMinutes
                    habit.sortOrder = rh.sortOrder
                    habit.archived = rh.archived
                    habit.updatedAt = rh.updatedAt
                }
            } else {
                habit = Habit(name: rh.name, type: HabitType(rawValue: rh.type) ?? .daily, goal: rh.goal,
                              maxExceptionsPerMonth: rh.maxExceptionsPerMonth, sortOrder: rh.sortOrder, createdAt: rh.createdAt)
                habit.id = rh.id
                habit.targetAttendance = rh.targetAttendance
                habit.totalGoal = rh.totalGoal ?? 0
                habit.minimumText = rh.minimumText ?? ""
                habit.isPriority = rh.isPriority ?? false
                habit.stackAnchorRaw = rh.stackAnchor ?? ""
                habit.reminderMinutes = rh.reminderMinutes ?? -1
                habit.archived = rh.archived
                habit.updatedAt = rh.updatedAt
                context.insert(habit)
                local.append(habit)
            }

            for c in rh.checkIns {
                if let l = habit.checkIns.first(where: { $0.date == c.date }) {
                    if c.updatedAt > l.updatedAt { l.count = c.count; l.crossed = c.crossed ?? false; l.minimal = c.minimal ?? false; l.skipped = c.skipped ?? false; l.skipReason = c.skipReason ?? ""; l.updatedAt = c.updatedAt }
                } else {
                    let x = CheckIn(date: c.date, count: c.count)
                    x.crossed = c.crossed ?? false
                    x.minimal = c.minimal ?? false
                    x.skipped = c.skipped ?? false
                    x.skipReason = c.skipReason ?? ""
                    x.updatedAt = c.updatedAt
                    context.insert(x)
                    x.habit = habit
                }
            }
            for e in rh.exceptions {
                if let l = habit.exceptions.first(where: { $0.date == e.date }) {
                    if e.updatedAt > l.updatedAt { l.removed = e.removed; l.updatedAt = e.updatedAt }
                } else {
                    let x = ExceptionMark(date: e.date)
                    x.removed = e.removed
                    x.updatedAt = e.updatedAt
                    context.insert(x)
                    x.habit = habit
                }
            }
            for p in rh.pauses {
                if let l = habit.pauses.first(where: { $0.start == p.start }) {
                    if p.updatedAt > l.updatedAt { l.end = p.end; l.removed = p.removed; l.updatedAt = p.updatedAt }
                } else {
                    let x = Pause(start: p.start, end: p.end)
                    x.removed = p.removed
                    x.updatedAt = p.updatedAt
                    context.insert(x)
                    x.habit = habit
                }
            }
        }
        try? context.save()
    }
}
