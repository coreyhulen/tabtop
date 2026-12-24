import Foundation
import TileCore
import TileEngine

let usage = """
tabtile: window-switching engine (step 1)

  tabtile doctor                 Check permission, displays and conflicts. Moves nothing.
  tabtile list                   Count the windows it can manage, per app. Moves nothing.
  tabtile bench [--rounds N]     Time workspace switches with your open windows, then
                                 put every window back. Default 20 rounds.
  tabtile restore                Bring windows back after a crash.
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func pad(_ text: String, _ width: Int) -> String {
    text.count >= width ? String(text.prefix(width)) : text + String(repeating: " ", count: width - text.count)
}

func ms(_ value: Double) -> String { String(format: "%8.1f", value) }

func requireTrust() {
    guard Engine.isTrusted else {
        fail("""
        No Accessibility permission. Allow the terminal app you run this from in
        System Settings > Privacy & Security > Accessibility. On macOS 27.3 it is under
        System & App Protection Override. Then quit and reopen the terminal.
        """)
    }
}

func doctor() {
    print("macOS:          \(ProcessInfo.processInfo.operatingSystemVersionString)")
    print("Permission:     \(Engine.isTrusted ? "granted" : "MISSING")")
    print("AeroSpace:      \(Engine.isAeroSpaceRunning ? "RUNNING, quit it before bench" : "not running")")
    print("Displays:       \(Engine.displays.count)")
    let parked = FileManager.default.fileExists(atPath: Journal.defaultURL.path)
    print("Crash recovery: \(parked ? "NEEDED, run tabtile restore" : "nothing to restore")")
}

func list() {
    requireTrust()
    let engine = Engine()
    engine.discover()
    for worker in engine.workers { print("\(pad(worker.name, 28)) \(worker.windows.count)") }
    print("\(engine.workers.reduce(0) { $0 + $1.windows.count }) windows in \(engine.workers.count) apps")
}

func restore() {
    requireTrust()
    let journal: Journal
    do {
        guard let saved = try Journal.load(from: Journal.defaultURL) else { return print("Nothing to restore.") }
        journal = saved
    } catch { fail("Could not read \(Journal.defaultURL.path): \(error)") }

    let engine = Engine()
    engine.discover()
    var moves: [Move] = []
    for worker in engine.workers {
        for window in worker.windows {
            if let entry = journal.entries.first(where: { $0.pid == worker.pid && $0.windowID == window.id }) {
                moves.append(Move(worker: worker, window: window, target: entry.origin))
            }
        }
    }
    let missing = journal.entries.count - moves.count
    let stuck = engine.restoreAndVerify(moves)
    print("Restored \(moves.count - stuck.count) of \(journal.entries.count) windows.")
    if missing > 0 { print("\(missing) were not found. They may be closed, hidden or minimized.") }
    guard stuck.isEmpty && missing == 0 else {
        fail("Kept the saved positions so you can run restore again. If those windows are gone, delete \(Journal.defaultURL.path)")
    }
    do { try Journal.remove(at: Journal.defaultURL) } catch { fail("Could not clear saved positions: \(error)") }
}

func parkingNote(_ move: Move, landed: CGPoint?, displays: [CGRect]) -> String {
    guard let landed else { return "parked position unknown" }
    let shown = Parking.visibleSize(CGRect(origin: landed, size: move.window.frame.size), displays)
    return "asked \(Int(move.target.x)),\(Int(move.target.y)) got \(Int(landed.x)),\(Int(landed.y)), "
        + "\(Int(shown.width))x\(Int(shown.height)) still showing"
}

func bench(rounds: Int) {
    requireTrust()
    if Engine.isAeroSpaceRunning { fail("AeroSpace is running and would fight over the windows. Quit it first.") }
    if FileManager.default.fileExists(atPath: Journal.defaultURL.path) {
        fail("An earlier run did not finish. Run: tabtile restore")
    }

    let engine = Engine()
    engine.discover()
    let displays = Engine.displays
    guard !engine.workers.isEmpty else { fail("Found no windows to test with.") }

    // Apps alternate between two pretend workspaces.
    var home: [[Move]] = [[], []]
    var parked: [[Move]] = [[], []]
    for (index, worker) in engine.workers.enumerated() {
        for window in worker.windows {
            home[index % 2].append(Move(worker: worker, window: window, target: window.frame.origin))
            parked[index % 2].append(Move(worker: worker, window: window,
                                          target: Parking.origin(for: window.frame, displays: displays)))
        }
    }
    let everything = home[0] + home[1]

    do {
        try Journal(entries: everything.map {
            .init(pid: $0.worker.pid, windowID: $0.window.id, origin: $0.target)
        }).save(to: Journal.defaultURL)
    } catch { fail("Could not save window positions, so nothing was moved: \(error)") }

    var cancelled = false
    let flag = NSLock()
    let signals = [SIGINT, SIGTERM, SIGHUP].map { number -> DispatchSourceSignal in
        signal(number, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
        source.setEventHandler { flag.lock(); cancelled = true; flag.unlock() }
        source.resume()
        return source
    }
    func isCancelled() -> Bool { flag.lock(); defer { flag.unlock() }; return cancelled }

    print("Switching \(everything.count) windows in \(engine.workers.count) apps, \(rounds) rounds. Ctrl-C stops and restores.")
    engine.prepare()
    var parkingNotes: [pid_t: String] = [:]
    func parkAndCheck(_ moves: [Move]) {
        _ = engine.perform(moves, limit: 1)
        Thread.sleep(forTimeInterval: 0.05)
        let origins = engine.currentOrigins(moves)
        for move in engine.misplaced(moves) {
            parkingNotes[move.worker.pid] = parkingNote(move, landed: origins[move.window.id], displays: displays)
        }
    }
    parkAndCheck(parked[0])
    _ = engine.perform(home[0], limit: 1)
    parkAndCheck(parked[1])

    var visible: [Double] = []
    var total: [Double] = []
    var perApp: [pid_t: [Double]] = [:]
    var trouble: [pid_t: Int] = [:]
    var current = 0
    for _ in 0..<rounds where !isCancelled() {
        let next = 1 - current
        let show = engine.perform(home[next], limit: 0.1)
        let hide = engine.perform(parked[current], limit: 0.1)
        visible.append(show.milliseconds)
        total.append(show.milliseconds + hide.milliseconds)
        for app in show.apps + hide.apps {
            perApp[app.pid, default: []].append(app.milliseconds)
            if app.failures > 0 { trouble[app.pid, default: 0] += 1 }
        }
        for pid in show.late + hide.late { trouble[pid, default: 0] += 1 }
        current = next
        Thread.sleep(forTimeInterval: 0.15)
    }

    let stuck = engine.restoreAndVerify(everything)
    engine.finish()
    signals.forEach { $0.cancel() }

    print("\n\(pad("Milliseconds", 28))   median      p95      max")
    if let v = Stats(visible) { print("\(pad("New tab in place", 28)) \(ms(v.median)) \(ms(v.p95)) \(ms(v.max))") }
    if let t = Stats(total) { print("\(pad("Whole switch", 28)) \(ms(t.median)) \(ms(t.p95)) \(ms(t.max))") }
    print("\nPer app, slowest first")
    let rows = engine.workers.compactMap { w in perApp[w.pid].flatMap(Stats.init).map { (w, $0) } }
    for (worker, stats) in rows.sorted(by: { $0.1.p95 > $1.1.p95 }) {
        var note = ""
        if let n = trouble[worker.pid] { note += "  slow or refused \(n)x" }
        if let parkingNote = parkingNotes[worker.pid] { note += "  " + parkingNote }
        print("\(pad(worker.name, 28)) \(ms(stats.median)) \(ms(stats.p95)) \(ms(stats.max))\(note)")
    }
    // Apps that never answered inside the limit have no timing row.
    for worker in engine.workers where perApp[worker.pid] == nil && trouble[worker.pid] != nil {
        print("\(pad(worker.name, 28)) never answered in time")
    }
    if let v = Stats(visible) {
        print("\nTarget: new tab in place under 50 ms at p95. \(v.p95 < 50 ? "MET" : "MISSED")")
    }
    print("Times are when apps confirmed the move, not when the screen redrew.")

    guard stuck.isEmpty else {
        fail("\(stuck.count) windows did not go back (\(Set(stuck.map(\.worker.name)).sorted().joined(separator: ", "))). Run: tabtile restore")
    }
    do { try Journal.remove(at: Journal.defaultURL) } catch { fail("Could not clear saved positions: \(error)") }
    print("All windows are back where they were.")
}

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "doctor": doctor()
case "list": list()
case "restore": restore()
case "bench":
    if arguments.count == 1 {
        bench(rounds: 20)
    } else if arguments.count == 3, arguments[1] == "--rounds", let n = Int(arguments[2]), (1...1000).contains(n) {
        bench(rounds: n)
    } else {
        fail(usage)
    }
default: print(usage)
}
