// SPDX-License-Identifier: MIT

import AppKit
import ApplicationServices
import TileCore

public struct Move {
    public let worker: AppWorker
    public let window: ManagedWindow
    public let target: CGPoint
    public let size: CGSize?

    public init(worker: AppWorker, window: ManagedWindow, target: CGPoint, size: CGSize? = nil) {
        self.worker = worker
        self.window = window
        self.target = target
        self.size = size
    }
}

public struct AppTiming {
    public let pid: pid_t
    public let milliseconds: Double
    public let failures: Int
}

public struct BatchResult {
    public let milliseconds: Double
    public let apps: [AppTiming]
    public let late: [pid_t]
}

public final class Engine {
    public private(set) var workers: [AppWorker] = []
    private let moveEpoch = Epoch()

    public init() {}

    public static let appBundleID = "com.coreyhulen.tabtop"
    public static let aeroSpaceBundleID = "bobko.aerospace"

    public static var isAppRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: appBundleID).isEmpty
    }

    public static func setAnswerTimeout(_ seconds: Float) { AX.setGlobalTimeout(seconds) }

    public static func windowOwners() -> [CGWindowID: pid_t] {
        let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.reduce(into: [:]) { owners, info in
            if let id = info[kCGWindowNumber as String] as? CGWindowID, let pid = info[kCGWindowOwnerPID as String] as? pid_t {
                owners[id] = pid
            }
        }
    }

    public static func fullScreenWindowsOnOtherSpaces(among ids: Set<CGWindowID>, of pid: pid_t) -> [CGWindowID: CGRect] {
        guard !ids.isEmpty else { return [:] }
        let areas = fullScreenAreas
        return descriptions(of: ids).reduce(into: [:]) { frames, info in
            guard let id = info[kCGWindowNumber as String] as? CGWindowID, info[kCGWindowOwnerPID as String] as? pid_t == pid,
                  info[kCGWindowIsOnscreen as String] as? Bool != true,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  areas.contains(where: { Fit.close($0, frame) }) else { return }
            frames[id] = frame
        }
    }

    public static func framesOnScreen(of ids: Set<CGWindowID>) -> [CGWindowID: CGRect] {
        guard !ids.isEmpty else { return [:] }
        return descriptions(of: ids).reduce(into: [:]) { frames, info in
            guard let id = info[kCGWindowNumber as String] as? CGWindowID, info[kCGWindowIsOnscreen as String] as? Bool == true,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary else { return }
            frames[id] = CGRect(dictionaryRepresentation: bounds)
        }
    }

    static func level(of id: CGWindowID) -> Int? { descriptions(of: [id]).first?[kCGWindowLayer as String] as? Int }

    private static func descriptions(of ids: Set<CGWindowID>) -> [[String: Any]] {
        var pointers = ids.map { UnsafeRawPointer(bitPattern: UInt($0)) }
        let list = CFArrayCreate(nil, &pointers, pointers.count, nil)
        return CGWindowListCreateDescriptionFromArray(list) as? [[String: Any]] ?? []
    }

    private static var fullScreenAreas: [CGRect] {
        let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
        return NSScreen.screens.flatMap { screen in
            var belowNotch = screen.frame
            belowNotch.size.height -= screen.safeAreaInsets.top
            return [screen.frame, belowNotch].map { DisplayArea.topLeftOrigin(fromAppKit: $0, primaryHeight: primaryHeight) }
        }
    }

    public static var isTrusted: Bool { AXIsProcessTrusted() }

    public static var displays: [CGRect] {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        return ids.prefix(Int(count)).map(CGDisplayBounds)
    }

    public static var displayAreas: [DisplayArea] {
        let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
        return NSScreen.screens.map { screen in
            let safeTop = screen.frame.maxY - screen.safeAreaInsets.top
            var visible = screen.visibleFrame
            visible.size.height = min(visible.maxY, safeTop) - visible.minY
            return DisplayArea(id: displayID(of: screen),
                               bounds: DisplayArea.topLeftOrigin(fromAppKit: screen.frame, primaryHeight: primaryHeight),
                               usable: DisplayArea.topLeftOrigin(fromAppKit: visible, primaryHeight: primaryHeight))
        }
    }

    public static func displayID(of screen: NSScreen) -> DisplayID {
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return "display-\(number)" }
        return CFUUIDCreateString(nil, uuid) as String
    }

    public static var dockDescription: String {
        let dock = UserDefaults(suiteName: "com.apple.dock")
        let position = dock?.string(forKey: "orientation") ?? "bottom"
        return position + (dock?.bool(forKey: "autohide") == true ? ", hides automatically" : "")
    }

    public static var isAeroSpaceRunning: Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == aeroSpaceBundleID && !$0.isTerminated }
    }

    public func discover(timeout: Double = 3) {
        workers.forEach { $0.stop() }
        AX.setGlobalTimeout(1)
        let found = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isHidden && !$0.isTerminated }
            .map { AppWorker(app: $0) }

        let done = Collector<pid_t>()
        let group = DispatchGroup()
        for worker in found {
            group.enter()
            worker.submit {
                worker.discover()
                done.add(worker.pid)
                group.leave()
            }
        }
        _ = group.wait(timeout: .now() + timeout)
        let ready = Set(done.values)
        workers = found.filter { ready.contains($0.pid) && !$0.windows.isEmpty }
        found.filter { worker in !workers.contains { $0 === worker } }.forEach { $0.stop() }
    }

    public func prepare(answerTimeout: Float = 0.1) {
        runOnAll { $0.suspendEnhancedUI() }
        AX.setGlobalTimeout(answerTimeout)
    }

    public func finish() {
        AX.setGlobalTimeout(1)
        runOnAll { $0.resumeEnhancedUI() }
    }

    public func supersedeMoves() -> Int { moveEpoch.advance() }

    public func isCurrent(_ epoch: Int) -> Bool { moveEpoch.current == epoch }

    public func perform(_ moves: [Move], limit: Double, epoch: Int? = nil, keepingAnimationsOff: Bool = false,
                        onMoved: ((Int, Bool, CGRect?) -> Void)? = nil) -> BatchResult {
        let start = DispatchTime.now().uptimeNanoseconds
        let timings = Collector<AppTiming>()
        let group = DispatchGroup()
        let byApp = Dictionary(grouping: moves.enumerated()) { $0.element.worker.pid }
        let moveEpoch = moveEpoch
        let submittedEpoch = epoch ?? moveEpoch.current

        for (pid, appMoves) in byApp {
            group.enter()
            let worker = appMoves[0].element.worker
            worker.submit {
                let appStart = DispatchTime.now().uptimeNanoseconds
                var failures = 0
                if keepingAnimationsOff && moveEpoch.current == submittedEpoch { worker.suspendEnhancedUI() }
                for (index, move) in appMoves {
                    guard moveEpoch.current == submittedEpoch else { break }
                    let succeeded = worker.move(move.window, to: move.target, size: move.size) == .success
                    if !succeeded { failures += 1 }
                    onMoved?(index, succeeded, succeeded && move.size != nil ? worker.currentFrame(move.window) : nil)
                }
                if keepingAnimationsOff { worker.resumeEnhancedUI() }
                timings.add(AppTiming(pid: pid, milliseconds: Self.milliseconds(since: appStart), failures: failures))
                group.leave()
            }
        }
        _ = group.wait(timeout: .now() + limit)
        let elapsed = Self.milliseconds(since: start)
        let apps = timings.values
        let answered = Set(apps.map(\.pid))
        return BatchResult(milliseconds: elapsed, apps: apps,
                           late: byApp.keys.filter { !answered.contains($0) })
    }

    public func restoreAndVerify(_ moves: [Move], attempts: Int = 3, limit: Double = 5) -> [Move] {
        moveEpoch.advance()
        AX.setGlobalTimeout(1)
        var pending = moves
        for _ in 0..<attempts where !pending.isEmpty {
            _ = perform(pending, limit: limit)
            Thread.sleep(forTimeInterval: 0.05)
            pending = misplaced(pending, limit: limit)
        }
        return pending
    }

    public func misplaced(_ moves: [Move], limit: Double = 5) -> [Move] {
        let origins = currentOrigins(moves, limit: limit)
        return moves.filter { move in
            guard let at = origins[move.window.id] else { return true }
            return abs(at.x - move.target.x) > 2 || abs(at.y - move.target.y) > 2
        }
    }

    public func currentOrigins(_ moves: [Move], limit: Double = 5) -> [CGWindowID: CGPoint] {
        let answers = Collector<(CGWindowID, CGPoint)>()
        let group = DispatchGroup()
        for (_, appMoves) in Dictionary(grouping: moves, by: { $0.worker.pid }) {
            group.enter()
            appMoves[0].worker.submit {
                for move in appMoves {
                    if let at = move.worker.currentOrigin(move.window) { answers.add((move.window.id, at)) }
                }
                group.leave()
            }
        }
        _ = group.wait(timeout: .now() + limit)
        return Dictionary(answers.values, uniquingKeysWith: { _, latest in latest })
    }

    private func runOnAll(_ job: @escaping (AppWorker) -> Void) {
        let group = DispatchGroup()
        for worker in workers {
            group.enter()
            worker.submit { job(worker); group.leave() }
        }
        _ = group.wait(timeout: .now() + 2)
    }

    public static func milliseconds(since start: UInt64) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    }
}

final class Collector<T> {
    private let lock = NSLock()
    private var items: [T] = []
    func add(_ item: T) { lock.lock(); items.append(item); lock.unlock() }
    var values: [T] { lock.lock(); defer { lock.unlock() }; return items }
}
