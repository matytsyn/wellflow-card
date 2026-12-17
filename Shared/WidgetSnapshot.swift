import Darwin
import Foundation

struct WidgetSnapshot: Codable, Equatable {
    static let kind = "WellflowBalance"
    static let settingsURL = URL(string: "wellflow-widget://settings")!
    static let sample = WidgetSnapshot(connected: true, balance: Decimal(string: "24.87"),
                                       spending: Decimal(string: "0.2847"), day: Calendar.current.startOfDay(for: .now),
                                       asOf: .now, needsAttention: false)

    var connected = false
    var balance: Decimal?
    var spending: Decimal?
    var day: Date?
    var asOf: Date?
    var needsAttention = false

    func spending(on date: Date) -> Decimal? {
        day == Calendar.autoupdatingCurrent.startOfDay(for: date) ? spending : nil
    }

    private static var location: URL {
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home, isDirectory: true)
            .appendingPathComponent("Library/Application Support/Wellflow Desktop Widget", isDirectory: true)
    }

    static func load() throws -> Self? {
        do {
            let file = location.appendingPathComponent("snapshot.json")
            return try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    func save() throws {
        let manager = FileManager.default
        try manager.createDirectory(at: Self.location, withIntermediateDirectories: true,
                                    attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(self).write(to: Self.location.appendingPathComponent("snapshot.json"), options: .atomic)
    }
}
