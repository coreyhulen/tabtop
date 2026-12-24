import AppKit
import ApplicationServices

public struct ManagedWindow {
    public let id: CGWindowID
    public let frame: CGRect
    let element: AXUIElement
}

/// One thread per app. If the app hangs, only this thread waits.
public final class AppWorker {
    public let pid: pid_t
    public let name: String
    public private(set) var windows: [ManagedWindow] = []

    private let element: AXUIElement
    private let lock = NSCondition()
    private var jobs: [() -> Void] = []
    private var stopped = false
    private var hadEnhancedUI = false

    init(app: NSRunningApplication) {
        pid = app.processIdentifier
        name = app.localizedName ?? "pid \(app.processIdentifier)"
        element = AXUIElementCreateApplication(app.processIdentifier)
        let thread = Thread { [weak self] in
            while let job = self?.nextJob() { job() }
        }
        thread.name = "tabtile.\(name)"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    public func submit(_ job: @escaping () -> Void) {
        lock.lock()
        jobs.append(job)
        lock.signal()
        lock.unlock()
    }

    func stop() {
        lock.lock()
        stopped = true
        lock.signal()
        lock.unlock()
    }

    private func nextJob() -> (() -> Void)? {
        lock.lock()
        defer { lock.unlock() }
        while jobs.isEmpty && !stopped { lock.wait() }
        return jobs.isEmpty ? nil : jobs.removeFirst()
    }

    // The methods below must run on this worker's own thread.

    /// Finds normal, movable windows. Skips minimized, full-screen, dialog and palette windows.
    func discover() {
        windows = AX.windows(element).compactMap { window in
            guard AX.string(window, kAXSubroleAttribute) == kAXStandardWindowSubrole,
                  !AX.bool(window, kAXMinimizedAttribute),
                  !AX.bool(window, "AXFullScreen"),
                  let id = AX.windowID(window),
                  let origin = AX.position(window),
                  let size = AX.size(window)
            else { return nil }
            return ManagedWindow(id: id, frame: CGRect(origin: origin, size: size), element: window)
        }
    }

    /// Some helper tools turn this flag on, which makes apps animate every move.
    func suspendEnhancedUI() {
        hadEnhancedUI = AX.bool(element, "AXEnhancedUserInterface")
        if hadEnhancedUI { AX.setBool(element, "AXEnhancedUserInterface", false) }
    }

    func resumeEnhancedUI() {
        if hadEnhancedUI { AX.setBool(element, "AXEnhancedUserInterface", true) }
        hadEnhancedUI = false
    }

    func move(_ window: ManagedWindow, to point: CGPoint) -> AXError {
        AX.setPosition(window.element, point)
    }

    func currentOrigin(_ window: ManagedWindow) -> CGPoint? {
        AX.position(window.element)
    }
}
