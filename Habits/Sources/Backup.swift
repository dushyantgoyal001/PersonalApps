import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Plain copy of everything the app stores. Used for backup, restore and CSV.
struct BackupFile: Codable {
    struct HabitData: Codable {
        var id: UUID
        var name: String
        var type: String
        var goal: Int
        var maxExceptionsPerMonth: Int
        var targetAttendance: Int
        var totalGoal: Int?
        var sortOrder: Int
        var createdAt: Date
        var archived: Bool
        var checkIns: [CheckInData]
        var exceptions: [Date]
        var crossed: [Date]?
        var pauses: [PauseData]
    }
    struct CheckInData: Codable { var date: Date; var count: Int }
    struct PauseData: Codable { var start: Date; var end: Date? }

    var version = 1
    var exportedAt = Date()
    var habits: [HabitData]

    @MainActor
    static func capture(_ context: ModelContext) -> BackupFile {
        let all = (try? context.fetch(FetchDescriptor<Habit>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        return BackupFile(habits: all.map { h in
            HabitData(id: h.id, name: h.name, type: h.typeRaw, goal: h.goal,
                      maxExceptionsPerMonth: h.maxExceptionsPerMonth, targetAttendance: h.targetAttendance, totalGoal: h.totalGoal,
                      sortOrder: h.sortOrder, createdAt: h.createdAt, archived: h.archived,
                      checkIns: h.liveCheckIns.map { CheckInData(date: $0.date, count: $0.count) },
                      exceptions: h.liveExceptions.map(\.date),
                      crossed: h.liveCrosses.map(\.date),
                      pauses: h.livePauses.map { PauseData(start: $0.start, end: $0.end) })
        })
    }

    func encoded() throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(self)
    }

    static func decode(_ data: Data) throws -> BackupFile {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try d.decode(BackupFile.self, from: data)
    }

    /// Replaces everything on this device with the contents of the file.
    @MainActor
    func restore(into context: ModelContext) throws {
        for h in try context.fetch(FetchDescriptor<Habit>()) { SyncTombstones.record(h.id); context.delete(h) }
        for item in habits {
            let h = Habit(name: item.name, type: HabitType(rawValue: item.type) ?? .daily, goal: item.goal,
                          maxExceptionsPerMonth: item.maxExceptionsPerMonth, sortOrder: item.sortOrder,
                          createdAt: item.createdAt)
            h.id = item.id
            h.targetAttendance = item.targetAttendance
            h.totalGoal = item.totalGoal ?? 0
            h.archived = item.archived
            context.insert(h)
            for c in item.checkIns { let x = CheckIn(date: c.date, count: c.count); context.insert(x); x.habit = h }
            for d in item.crossed ?? [] { let x = CheckIn(date: d, count: 0); x.crossed = true; context.insert(x); x.habit = h }
            for e in item.exceptions { let x = ExceptionMark(date: e); context.insert(x); x.habit = h }
            for p in item.pauses { let x = Pause(start: p.start, end: p.end); context.insert(x); x.habit = h }
        }
        try context.save()
    }

    /// One row per habit per day with a check-in.
    func csv() -> String {
        let day = ISO8601DateFormatter()
        day.formatOptions = [.withFullDate]
        func esc(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        var lines = ["habit,type,goal,date,count,exception"]
        for h in habits {
            for c in h.checkIns.sorted(by: { $0.date < $1.date }) {
                lines.append("\(esc(h.name)),\(h.type),\(h.goal),\(day.string(from: c.date)),\(c.count),0")
            }
            for e in h.exceptions.sorted() {
                lines.append("\(esc(h.name)),\(h.type),\(h.goal),\(day.string(from: e)),0,1")
            }
        }
        return lines.joined(separator: "\n")
    }
}

/// One document type for every export. Several exporters on one screen clash in SwiftUI, so Settings uses just one.
struct ExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .commaSeparatedText, .plainText] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
