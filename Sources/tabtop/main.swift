// SPDX-License-Identifier: MIT

import AppKit
import TabtopControl
import TileCore
import TileEngine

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

func doctor(isJSON: Bool) {
    let isSaved = FileManager.default.fileExists(atPath: Journal.defaultURL.path)
    if isJSON {
        return printJSON(.object([
            "macOS": .string(ProcessInfo.processInfo.operatingSystemVersionString), "hasPermission": .bool(Engine.isTrusted),
            "isAeroSpaceRunning": .bool(Engine.isAeroSpaceRunning), "isTabtopRunning": .bool(Engine.isAppRunning),
            "displays": .number(Double(Engine.displays.count)), "needsRestore": .bool(isSaved && !Engine.isAppRunning),
        ]))
    }
    print("macOS:          \(ProcessInfo.processInfo.operatingSystemVersionString)")
    print("Permission:     \(Engine.isTrusted ? "granted" : "MISSING, only list, bench, parktest and restore need it")")
    print("AeroSpace:      \(Engine.isAeroSpaceRunning ? "RUNNING, quit it before bench" : "not running")")
    print("Tabtop app:     \(Engine.isAppRunning ? "running" : "not running")")
    print("Displays:       \(Engine.displays.count)")
    let recovery = Engine.isAppRunning ? "saved while Tabtop runs" : "NEEDED, open Tabtop or run tabtop restore"
    print("Crash recovery: \(isSaved ? recovery : "nothing to restore")")
}

func list(isJSON: Bool) {
    requireTrust()
    let engine = Engine()
    engine.discover()
    if isJSON { return printJSON(.array(engine.workers.map { .object(["app": .string($0.name), "windows": .number(Double($0.windows.count))]) })) }
    for worker in engine.workers { print("\(pad(worker.name, 28)) \(worker.windows.count)") }
    print("\(engine.workers.reduce(0) { $0 + $1.windows.count }) windows in \(engine.workers.count) apps")
}

func printJSON(_ value: JSONValue) { print(value.text(pretty: true)) }

func installLink(in wanted: String?) throws {
    let path = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
    print(try CommandLink.install(command: CommandLink.runningCommand, path: path, folder: wanted))
}

func restore() {
    requireTrust()
    if Engine.isAppRunning { fail("Tabtop is running and looks after your windows. Quit it to put them back.") }
    let journal: Journal
    do {
        guard let saved = try Journal.load(from: Journal.defaultURL) else { return print("Nothing to restore.") }
        journal = saved.keeping(windowsOwnedBy: Engine.windowOwners())
    } catch { fail("Could not read \(Journal.defaultURL.path): \(error)") }

    let engine = Engine()
    engine.discover()
    let displays = Engine.displayAreas
    var moves: [Move] = []
    for worker in engine.workers {
        for window in worker.windows {
            if let entry = journal.entries.first(where: { $0.pid == worker.pid && $0.windowID == window.id }) {
                let frame = Fit.recovered(entry.frame(currentSize: window.frame.size), displays)
                moves.append(Move(worker: worker, window: window, target: frame.origin,
                                  size: entry.size == nil ? nil : frame.size))
            }
        }
    }
    let missing = journal.entries.count - moves.count
    let stuck = engine.restoreAndVerify(moves)
    print("Restored \(moves.count - stuck.count) of \(journal.entries.count) windows.")
    if missing > 0 { print("\(missing) could not be reached. They may be hidden, minimized or on another Space.") }
    guard stuck.isEmpty && missing == 0 else {
        fail("Kept the saved positions so you can run restore again.")
    }
    do { try Journal.remove(at: Journal.defaultURL) } catch { fail("Could not clear saved positions: \(error)") }
}

func parkingNote(_ move: Move, landed: CGPoint?, displays: [CGRect]) -> String? {
    guard let landed else { return "parked position unknown" }
    let shown = Parking.visibleSize(CGRect(origin: landed, size: move.window.frame.size), displays)
    if shown.width <= 1 { return nil }
    return "asked \(Int(move.target.x)),\(Int(move.target.y)) got \(Int(landed.x)),\(Int(landed.y)), "
        + "\(Int(shown.width))x\(Int(shown.height)) still showing"
}

func discoverForMoving() -> Engine {
    requireTrust()
    if Engine.isAeroSpaceRunning { fail("AeroSpace is running and would fight over the windows. Quit it first.") }
    if Engine.isAppRunning { fail("Tabtop is running. Quit it first.") }
    if FileManager.default.fileExists(atPath: Journal.defaultURL.path) {
        fail("An earlier run did not finish. Run: tabtop restore")
    }
    let engine = Engine()
    engine.discover()
    guard !engine.workers.isEmpty else { fail("Found no windows to test with.") }
    return engine
}

func movingSafely(_ engine: Engine, home: [Move], answerTimeout: Float = 0.1,
                  _ body: (_ isCancelled: () -> Bool) -> Void) -> [Move] {
    do {
        try Journal(entries: home.map {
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
    engine.prepare(answerTimeout: answerTimeout)
    body { flag.lock(); defer { flag.unlock() }; return cancelled }
    let stuck = engine.restoreAndVerify(home)
    engine.finish()
    signals.forEach { $0.cancel() }
    return stuck
}

func confirmRestored(_ stuck: [Move]) {
    guard stuck.isEmpty else {
        fail("\(stuck.count) windows did not go back (\(Set(stuck.map(\.worker.name)).sorted().joined(separator: ", "))). Run: tabtop restore")
    }
    do { try Journal.remove(at: Journal.defaultURL) } catch { fail("Could not clear saved positions: \(error)") }
    print("All windows are back where they were.")
}

func describe(_ point: CGPoint?) -> String {
    point.map { "\(Int($0.x)),\(Int($0.y))" } ?? "no answer"
}

func describe(_ size: CGSize) -> String { "\(Int(size.width))x\(Int(size.height))" }

func describe(_ rect: CGRect) -> String { "\(describe(rect.size)) at \(describe(rect.origin))" }

func showing(_ frame: CGRect, on displays: [CGRect]) -> String {
    let parts = displays.enumerated().compactMap { index, display -> String? in
        let shown = Parking.visibleSize(frame, [display])
        guard shown != .zero else { return nil }
        return displays.count == 1 ? describe(shown) : "\(describe(shown)) on display \(index + 1)"
    }
    return parts.isEmpty ? "nothing" : parts.joined(separator: ", ")
}

struct ParkReading {
    let move: Move
    let immediately: CGPoint?
    let settled: CGPoint?
}

func parktest() {
    let engine = discoverForMoving()
    let areas = Engine.displayAreas
    let displays = areas.map(\.bounds)
    guard !displays.isEmpty else { fail("Found no displays.") }
    let home = engine.workers.flatMap { worker in
        worker.windows.map { Move(worker: worker, window: $0, target: $0.frame.origin) }
    }

    for (index, area) in areas.enumerated() {
        print("Display \(index + 1): full \(describe(area.bounds)), usable \(describe(area.usable))")
    }
    print("Dock: \(Engine.dockDescription)")
    print("Parking \(home.count) windows in \(ParkTarget.allCases.count) places. Ctrl-C stops and restores.")

    var readings: [ParkTarget: [ParkReading]] = [:]
    let stuck = movingSafely(engine, home: home, answerTimeout: 1) { isCancelled in
        for target in ParkTarget.allCases where !isCancelled() {
            let moves = home.map {
                Move(worker: $0.worker, window: $0.window,
                     target: target.origin(for: $0.window.frame, displays: areas))
            }
            _ = engine.perform(moves, limit: 3)
            let immediately = engine.currentOrigins(moves)
            Thread.sleep(forTimeInterval: 0.25)
            let settled = engine.currentOrigins(moves)
            readings[target] = moves.map {
                ParkReading(move: $0, immediately: immediately[$0.window.id], settled: settled[$0.window.id])
            }
            _ = engine.perform(home, limit: 3)
            Thread.sleep(forTimeInterval: 0.25)
        }
    }

    var visibleAreas: [ParkTarget: [UInt32: CGFloat]] = [:]
    for target in ParkTarget.allCases {
        guard let rows = readings[target] else { continue }
        print("\n\(target.rawValue)")
        print("\(pad("App", 24)) \(pad("Size", 10)) \(pad("Asked", 11)) \(pad("Right away", 11)) \(pad("After 250ms", 11)) Showing")
        for row in rows {
            let size = row.move.window.frame.size
            let shown = row.settled.map { showing(CGRect(origin: $0, size: size), on: displays) }
            if let settled = row.settled {
                visibleAreas[target, default: [:]][row.move.window.id] =
                    Parking.visibleArea(CGRect(origin: settled, size: size), displays)
            }
            print("\(pad(row.move.worker.name, 24)) \(pad(describe(size), 10)) \(pad(describe(row.move.target), 11)) "
                + "\(pad(describe(row.immediately), 11)) \(pad(describe(row.settled), 11)) \(shown ?? "unknown")")
        }
    }

    if readings.count == ParkTarget.allCases.count {
        let totals = ParkComparison.totals(visibleAreas)
        let compared = ParkComparison.windowsAnsweredEverywhere(visibleAreas).count
        print("\nTotal still showing, for the \(compared) of \(home.count) windows that answered every time")
        for total in totals { print("\(pad(total.target.rawValue, 28)) \(Int(total.visibleArea)) square points") }
        let best = ParkComparison.best(totals)
        print("Least showing: \(best.isEmpty ? "unknown" : best.map(\.rawValue).joined(separator: " = "))")
        print("Area behind the Dock counts as showing.")
    } else {
        print("\nStopped early, so there is no comparison.")
    }
    confirmRestored(stuck)
}

func bench(rounds: Int) {
    let engine = discoverForMoving()
    let displays = Engine.displays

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

    print("Switching \(everything.count) windows in \(engine.workers.count) apps, \(rounds) rounds. Ctrl-C stops and restores.")
    var parkingNotes: [pid_t: String] = [:]
    func parkAndCheck(_ moves: [Move]) {
        _ = engine.perform(moves, limit: 1)
        Thread.sleep(forTimeInterval: 0.05)
        let origins = engine.currentOrigins(moves)
        for move in engine.misplaced(moves) {
            parkingNotes[move.worker.pid] = parkingNote(move, landed: origins[move.window.id], displays: displays)
        }
    }
    var visible: [Double] = []
    var total: [Double] = []
    var perApp: [pid_t: [Double]] = [:]
    var trouble: [pid_t: Int] = [:]
    let stuck = movingSafely(engine, home: everything) { isCancelled in
        parkAndCheck(parked[0])
        _ = engine.perform(home[0], limit: 1)
        parkAndCheck(parked[1])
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
    }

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
    for worker in engine.workers where perApp[worker.pid] == nil && trouble[worker.pid] != nil {
        print("\(pad(worker.name, 28)) never answered in time")
    }
    if let v = Stats(visible) {
        print("\nTarget: new tab in place under 50 ms at p95. \(v.p95 < 50 ? "MET" : "MISSED")")
    }
    print("Times are when apps confirmed the move, not when the screen redrew.")

    confirmRestored(stuck)
}

func serveAIApp() {
    signal(SIGPIPE, SIG_IGN)
    if isatty(STDIN_FILENO) != 0 { FileHandle.standardError.write(Data("An AI app starts this itself. “tabtop ai setup” shows how to connect one. Press Ctrl-D to leave.\n".utf8)) }
    let folder = Journal.defaultURL.deletingLastPathComponent()
    let command = CommandLink.runningCommand
    let server = MCPServer(version: AISetup.version(of: command), greet: { name in
        (try? ControlClient.ask(Request(connecting: AIClient(name: name, command: command.path)), folder: folder))?.error == nil
    }) { call in
        try runner.explainingSilence { try ControlClient.ask(Request(call), folder: folder) }
    }
    server.serve(input: STDIN_FILENO, output: STDOUT_FILENO)
}

func runHere(_ invocation: Invocation) throws {
    func value(_ name: String) -> String? { invocation.arguments[name]?.first }
    switch invocation.command[0] {
    case "doctor": doctor(isJSON: invocation.isJSON)
    case "list": list(isJSON: invocation.isJSON)
    case "restore": restore()
    case "parktest": parktest()
    case "bench":
        guard let rounds = Int(value("rounds") ?? "20"), (1...1000).contains(rounds) else { throw ControlError.usage("rounds must be a whole number from 1 to 1000.") }
        bench(rounds: rounds)
    case "mcp": serveAIApp()
    case "ai": print(AISetup.text(for: value("app").flatMap(AIApp.init), command: CommandLink.runningCommand.path))
    case "install-cli": try installLink(in: value("folder"))
    case "completions": print(Help.zsh, terminator: "")
    default: print(Help.markdown, terminator: "")
    }
}

setvbuf(stdout, nil, _IOLBF, 0)
var runner = Runner(folder: Journal.defaultURL.deletingLastPathComponent(), out: { print($0) },
                    err: { FileHandle.standardError.write(Data(($0 + "\n").utf8)) })
runner.isAppRunning = { Engine.isAppRunning }
runner.appName = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)?.deletingPathExtension().lastPathComponent ?? $0 }
runner.here = runHere
exit(runner.run(Array(CommandLine.arguments.dropFirst())))
