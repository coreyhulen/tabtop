// SPDX-License-Identifier: MIT

import AppKit
import ApplicationServices

public struct ManagedWindow {
    public let id: CGWindowID
    public let frame: CGRect
    let element: AXUIElement

    public func isSameElement(as other: AXUIElement) -> Bool { CFEqual(element, other) }
}

public struct WindowSnapshot {
    public let window: ManagedWindow
    public let isStandard: Bool
    public let isDialog: Bool
    public let isMinimized: Bool
    public let isFullScreen: Bool
    public let isResizable: Bool?
    public let title: String?
}

public final class AppWorker {
    public let pid: pid_t
    public let name: String
    public private(set) var windows: [ManagedWindow] = []

    let element: AXUIElement
    private let lock = NSCondition()
    private var jobs: [() -> Void] = []
    private var stopped = false
    private var hadEnhancedUI = false

    public init(app: NSRunningApplication) {
        pid = app.processIdentifier
        name = app.localizedName ?? "pid \(app.processIdentifier)"
        element = AXUIElementCreateApplication(app.processIdentifier)
        let thread = Thread { [weak self] in
            while let job = self?.nextJob() { autoreleasepool { job() } }
        }
        thread.name = "tabtop.\(name)"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    public func submit(_ job: @escaping () -> Void) {
        lock.lock()
        jobs.append(job)
        lock.signal()
        lock.unlock()
    }

    public func stop() {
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

    func discover() {
        windows = (snapshot(readingTitles: false) ?? [])
            .filter { $0.isStandard && !$0.isMinimized && !$0.isFullScreen }
            .map(\.window)
    }

    public func snapshot(readingTitles: Bool, known: Set<CGWindowID> = []) -> [WindowSnapshot]? {
        var names = [kAXSubroleAttribute, kAXMinimizedAttribute, "AXFullScreen", kAXPositionAttribute, kAXSizeAttribute]
        if readingTitles { names.append(kAXTitleAttribute) }
        return AX.windows(element)?.compactMap { window in
            guard let id = AX.windowID(window), let values = AX.values(window, names),
                  let origin = AX.point(values[3]), let size = AX.size(values[4]) else { return nil }
            let subrole = values[0] as? String
            return WindowSnapshot(window: ManagedWindow(id: id, frame: CGRect(origin: origin, size: size), element: window),
                                  isStandard: subrole == kAXStandardWindowSubrole,
                                  isDialog: subrole == kAXDialogSubrole && !known.contains(id) && isOwnDialog(window, id),
                                  isMinimized: values[1] as? Bool ?? false,
                                  isFullScreen: values[2] as? Bool ?? false,
                                  isResizable: known.contains(id) ? nil : AX.isSettable(window, kAXSizeAttribute),
                                  title: readingTitles ? values[5] as? String : nil)
        }
    }

    private func isOwnDialog(_ window: AXUIElement, _ id: CGWindowID) -> Bool {
        Self.staysWithItsApp(isModal: AX.bool(window, kAXModalAttribute), hasCloseButton: AX.child(window, kAXCloseButtonAttribute) != nil,
                             level: Engine.level(of: id))
    }

    static func staysWithItsApp(isModal: Bool, hasCloseButton: Bool, level: Int?) -> Bool {
        guard isModal || hasCloseButton, let level else { return false }
        return [CGWindowLevelKey.normalWindow, .modalPanelWindow].contains { Int(CGWindowLevelForKey($0)) == level }
    }

    public func focusedWindowID() -> CGWindowID? {
        guard let raw = AX.value(element, kAXFocusedWindowAttribute), CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return AX.windowID(raw as! AXUIElement)
    }

    public func focus(_ window: ManagedWindow) {
        AX.setBool(window.element, kAXMainAttribute, true)
        AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        AX.setBool(element, kAXFrontmostAttribute, true)
    }

    public func title(_ window: ManagedWindow) -> String? { AX.value(window.element, kAXTitleAttribute) as? String }

    public func raise(_ window: ManagedWindow) { AXUIElementPerformAction(window.element, kAXRaiseAction as CFString) }

    public func bringToFront() { AX.setBool(element, kAXFrontmostAttribute, true) }

    public func isDesktop(at point: CGPoint) -> Bool {
        var found: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &found) == .success,
              let found else { return false }
        var owner: pid_t = 0
        return AXUIElementGetPid(found, &owner) == .success && owner == pid && AX.value(found, kAXWindowAttribute) == nil
    }

    public func openNewWindow() -> Bool {
        guard let bar = AX.child(element, kAXMenuBarAttribute) else { return false }
        for title in AX.children(bar).dropFirst().prefix(4) {
            if let item = NewWindowMenu.find(in: AX.children(title).flatMap(AX.menuItems)) {
                return AXUIElementPerformAction(item.element, kAXPressAction as CFString) == .success
            }
        }
        return false
    }

    func suspendEnhancedUI() {
        hadEnhancedUI = AX.bool(element, "AXEnhancedUserInterface")
        if hadEnhancedUI { AX.setBool(element, "AXEnhancedUserInterface", false) }
    }

    func resumeEnhancedUI() {
        if hadEnhancedUI { AX.setBool(element, "AXEnhancedUserInterface", true) }
        hadEnhancedUI = false
    }

    func move(_ window: ManagedWindow, to point: CGPoint, size: CGSize? = nil) -> AXError {
        guard let size else { return AX.setPosition(window.element, point) }
        _ = AX.setPosition(window.element, point)
        let resized = AX.setSize(window.element, size)
        let moved = AX.setPosition(window.element, point)
        return moved == .success && resized == .cannotComplete ? resized : moved
    }

    public func currentFrame(_ window: ManagedWindow) -> CGRect? { AX.frame(window.element) }

    func currentOrigin(_ window: ManagedWindow) -> CGPoint? { AX.position(window.element) }
}
