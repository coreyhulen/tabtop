// SPDX-License-Identifier: MIT

import Foundation
import os
import TileCore

let log = Logger(subsystem: "com.coreyhulen.tabtop", category: "app")
let switchLog = Logger(subsystem: "com.coreyhulen.tabtop", category: "switch")

final class StateStore {
    static let folder = Journal.defaultURL.deletingLastPathComponent()

    private let url: URL
    private let queue = DispatchQueue(label: "tabtop.state", qos: .utility)
    private var pending: DispatchWorkItem?

    init(url: URL = StateStore.folder.appendingPathComponent("tabs.json")) {
        self.url = url
    }

    func load() -> SavedDesk? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        do {
            return try JSONDecoder().decode(SavedDesk.self, from: data)
        } catch {
            let aside = url.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: url, to: aside)
            log.error("Saved tabs were unreadable and were set aside: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    func save(_ state: SavedDesk) {
        pending?.cancel()
        let work = DispatchWorkItem { [url] in Self.write(state, to: url) }
        pending = work
        queue.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    func saveNow(_ state: SavedDesk) {
        pending?.cancel()
        queue.sync { Self.write(state, to: url) }
    }

    private static func write(_ state: SavedDesk, to url: URL) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(state).write(to: url, options: .atomic)
        } catch {
            log.error("Could not save tabs: \(error.localizedDescription, privacy: .public)")
        }
    }
}
