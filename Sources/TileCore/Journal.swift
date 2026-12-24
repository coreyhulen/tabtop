import CoreGraphics
import Foundation

/// Original window positions, written to disk before anything moves.
/// If the tool dies mid-switch, `tabtile restore` reads this to bring windows back.
public struct Journal: Codable, Equatable {
    public struct Entry: Codable, Equatable {
        public let pid: Int32
        public let windowID: UInt32
        public let x: Double
        public let y: Double

        public init(pid: Int32, windowID: UInt32, origin: CGPoint) {
            self.pid = pid
            self.windowID = windowID
            x = origin.x
            y = origin.y
        }

        public var origin: CGPoint { CGPoint(x: x, y: y) }
    }

    public var entries: [Entry]
    public init(entries: [Entry]) { self.entries = entries }

    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/TabTile/journal.json")
    }

    public static func load(from url: URL) throws -> Journal? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(Journal.self, from: Data(contentsOf: url))
    }

    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }

    public static func remove(at url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }
}
