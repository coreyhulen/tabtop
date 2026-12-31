// SPDX-License-Identifier: MIT

import Foundation
import TileCore

final class ChromePageKeeper {
    static let app = "com.google.Chrome"
    static let file = StateStore.folder.appendingPathComponent("chrome-pages.json")

    private let url: URL
    private let pause: TimeInterval
    private let script: (String, Int32, Data?) -> Data?
    private let queue = DispatchQueue(label: "tabtop.chrome", qos: .utility)
    private var pending: DispatchWorkItem?
    private(set) var pages = ChromePages()
    private(set) var isOn = false

    init(url: URL = ChromePageKeeper.file, pause: TimeInterval = 20, script: @escaping (String, Int32, Data?) -> Data? = ChromeScript.run) {
        self.url = url
        self.pause = pause
        self.script = script
    }

    func setOn(_ value: Bool) {
        guard value != isOn else { return }
        isOn = value
        if value {
            pages = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(ChromePages.self, from: $0) } ?? ChromePages()
        } else {
            pending?.cancel()
            pending = nil
            pages = ChromePages()
            try? FileManager.default.removeItem(at: url)
        }
    }

    func changed(_ pid: Int32, after delay: TimeInterval? = nil, state: @escaping () -> Desk?) {
        guard isOn, pending == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.pending = nil
            self?.read(pid) { found in
                guard let self, let desk = state() else { return }
                var next = self.pages
                next.remember(ChromePages.match(desk.numberedWindows(of: Self.app), to: found),
                              numbers: Set(desk.workspaces.slots(for: Self.app).map(\.number)))
                guard next != self.pages else { return }
                self.pages = next
                self.save()
            }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (delay ?? pause), execute: work)
    }

    func fillBlankWindows(_ pid: Int32, state: @escaping () -> Desk?) {
        guard isOn, !pages.windows.isEmpty else { return }
        read(pid) { [weak self] found in
            guard let self, let desk = state() else { return }
            for (number, window) in ChromePages.match(desk.numberedWindows(of: Self.app), to: found) where window.isBlank {
                self.send(number, to: window.id, pid) { _ in }
            }
        }
    }

    func openWindow(_ number: Int, _ pid: Int32, done: @escaping (Bool) -> Void) -> Bool { send(number, to: nil, pid, done: done) }

    @discardableResult
    private func send(_ number: Int, to window: String?, _ pid: Int32, done: @escaping (Bool) -> Void) -> Bool {
        guard isOn, let saved = pages.windows[number],
              let order = try? JSONEncoder().encode(ChromeScript.Order(id: window, addresses: saved.addresses, active: saved.active, blank: ChromeWindow.blankPages.sorted()))
        else { return false }
        queue.async { [script] in
            let worked = script(ChromeScript.open, pid, order) != nil
            DispatchQueue.main.async { done(worked) }
        }
        return true
    }

    private func read(_ pid: Int32, _ found: @escaping ([ChromeWindow]) -> Void) {
        queue.async { [weak self, script] in
            let windows = script(ChromeScript.read, pid, nil).flatMap { try? JSONDecoder().decode([ChromeWindow].self, from: $0) }
            if windows == nil { log.info("Could not read Chrome's pages") }
            DispatchQueue.main.async { if let windows, self?.isOn == true { found(windows) } }
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(pages) else { return }
        let draft = url.appendingPathExtension("new")
        let files = FileManager.default
        try? files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? files.removeItem(at: draft)
        guard files.createFile(atPath: draft.path, contents: data, attributes: [.posixPermissions: 0o600]), rename(draft.path, url.path) == 0 else {
            log.error("Could not save Chrome's pages")
            return
        }
    }
}
