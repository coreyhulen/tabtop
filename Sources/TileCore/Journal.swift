// SPDX-License-Identifier: MIT

import CoreGraphics
import Foundation

public struct Journal: Codable, Equatable {
    public struct Entry: Codable, Equatable {
        public let pid: Int32
        public let windowID: UInt32
        public let x: Double
        public let y: Double
        public let width: Double?
        public let height: Double?

        public init(pid: Int32, windowID: UInt32, origin: CGPoint, size: CGSize? = nil) {
            self.pid = pid
            self.windowID = windowID
            x = origin.x
            y = origin.y
            width = size.map { Double($0.width) }
            height = size.map { Double($0.height) }
        }

        public var origin: CGPoint { CGPoint(x: x, y: y) }

        public var size: CGSize? {
            guard let width, let height else { return nil }
            return CGSize(width: width, height: height)
        }

        public func frame(currentSize: CGSize) -> CGRect { CGRect(origin: origin, size: size ?? currentSize) }
    }

    public var entries: [Entry]
    public init(entries: [Entry]) { self.entries = entries }

    public func keeping(windowsOwnedBy owners: [UInt32: Int32]) -> Journal {
        Journal(entries: entries.filter { owners[$0.windowID] == $0.pid })
    }

    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Tabtop/journal.json")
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
