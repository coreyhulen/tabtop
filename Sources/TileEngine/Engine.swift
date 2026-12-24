import AppKit
import ApplicationServices
import TileCore

public struct Move {
    public let worker: AppWorker
    public let window: ManagedWindow
    public let target: CGPoint

    public init(worker: AppWorker, window: ManagedWindow, target: CGPoint) {
        self.worker = worker
        self.window = window
        self.target = target
    }
}

public struct AppTiming {
    public let pid: pid_t
    public let milliseconds: Double
    public let failures: Int
}

public struct BatchResult {
    /// Time until every app answered, or until the wait limit.
    public let milliseconds: Double
    public let apps: [AppTiming]
    /// Apps that had not answered by the wait limit.
    public let late: [pid_t]
}

public final class Engine {
    public private(set) var workers: [AppWorker] = []
    private let moveEpoch = Epoch()

    public init() {}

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
            DisplayArea(bounds: DisplayArea.topLeftOrigin(fromAppKit: screen.frame, primaryHeight: primaryHeight),
                        usable: DisplayArea.topLeftOrigin(fromAppKit: screen.visibleFrame, primaryHeight: primaryHeight))
        }
    }

    public static var dockDescription: String {
        let dock = UserDefaults(suiteName: "com.apple.dock")
        let position = dock?.string(forKey: "orientation") ?? "bottom"
        return position + (dock?.bool(forKey: "autohide") == true ? ", hides automatically" : "")
    }

    public static var isAeroSpaceRunning: Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "bobko.aerospace" }
    }

    /// Lists windows in all normal apps. Apps that do not answer in time are left out.
    public func discover(timeout: Double = 3) {
        workers.forEach { $0.stop() }
        AX.setGlobalTimeout(1)
        let found = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isHidden && !$0.isTerminated }
            .map(AppWorker.init)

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

    public func perform(_ moves: [Move], limit: Double) -> BatchResult {
        let start = DispatchTime.now().uptimeNanoseconds
        let timings = Collector<AppTiming>()
        let group = DispatchGroup()
        let byApp = Dictionary(grouping: moves) { $0.worker.pid }
        let moveEpoch = moveEpoch
        let submittedEpoch = moveEpoch.current

        for (pid, appMoves) in byApp {
            group.enter()
            appMoves[0].worker.submit {
                let appStart = DispatchTime.now().uptimeNanoseconds
                var failures = 0
                for move in appMoves {
                    guard moveEpoch.current == submittedEpoch else { break }
                    if move.worker.move(move.window, to: move.target) != .success { failures += 1 }
                }
                timings.add(AppTiming(pid: pid, milliseconds: Self.ms(since: appStart), failures: failures))
                group.leave()
            }
        }
        _ = group.wait(timeout: .now() + limit)
        let elapsed = Self.ms(since: start)
        let apps = timings.values
        let answered = Set(apps.map(\.pid))
        return BatchResult(milliseconds: elapsed, apps: apps,
                           late: byApp.keys.filter { !answered.contains($0) })
    }

    public func restoreAndVerify(_ moves: [Move]) -> [Move] {
        moveEpoch.advance()
        AX.setGlobalTimeout(1)
        var pending = moves
        for _ in 0..<3 where !pending.isEmpty {
            _ = perform(pending, limit: 5)
            Thread.sleep(forTimeInterval: 0.05)
            pending = misplaced(pending)
        }
        return pending
    }

    public func misplaced(_ moves: [Move]) -> [Move] {
        let origins = currentOrigins(moves)
        return moves.filter { move in
            guard let at = origins[move.window.id] else { return true }
            return abs(at.x - move.target.x) > 2 || abs(at.y - move.target.y) > 2
        }
    }

    public func currentOrigins(_ moves: [Move]) -> [CGWindowID: CGPoint] {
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
        _ = group.wait(timeout: .now() + 5)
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

    static func ms(since start: UInt64) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    }
}

/// A list that several worker threads can add to.
final class Collector<T> {
    private let lock = NSLock()
    private var items: [T] = []
    func add(_ item: T) { lock.lock(); items.append(item); lock.unlock() }
    var values: [T] { lock.lock(); defer { lock.unlock() }; return items }
}
