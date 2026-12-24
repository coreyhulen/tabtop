// SPDX-License-Identifier: MIT

import AppKit

enum CaptureCover {
    private typealias Connection = @convention(c) () -> UInt32
    private typealias MakeRegion = @convention(c) (UnsafePointer<CGRect>, Int32, UnsafeMutablePointer<Unmanaged<CFTypeRef>?>) -> Int32
    private typealias SetExcludedShape = @convention(c) (UInt32, UInt32, CFTypeRef?) -> Int32

    private struct Calls {
        let connection: Connection
        let makeRegion: MakeRegion
        let setExcludedShape: SetExcludedShape
    }

    private static let calls: Calls? = {
        func find<Function>(_ name: String, as type: Function.Type) -> Function? {
            dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
        }
        guard let connection = find("CGSMainConnectionID", as: Connection.self),
              let makeRegion = find("CGSNewRegionWithRectList", as: MakeRegion.self),
              let setExcludedShape = find("SLSSetWindowCaptureExcludeShape", as: SetExcludedShape.self) else { return nil }
        return Calls(connection: connection, makeRegion: makeRegion, setExcludedShape: setExcludedShape)
    }()

    static var isAvailable: Bool { calls != nil }
    static let wholeWindow = [CGRect(x: 0, y: 0, width: 20_000, height: 20_000)]

    @discardableResult
    static func cover(_ areas: [CGRect], of window: NSWindow) -> Bool {
        guard let calls, window.windowNumber > 0 else { return false }
        func setShape(_ shape: CFTypeRef?) -> Bool { calls.setExcludedShape(calls.connection(), UInt32(window.windowNumber), shape) == 0 }
        guard !areas.isEmpty else { return setShape(nil) }
        var region: Unmanaged<CFTypeRef>?
        guard calls.makeRegion(areas, Int32(areas.count), &region) == 0, let shape = region?.takeRetainedValue() else { return false }
        return setShape(shape)
    }
}

struct NameCover {
    private(set) var covered: [CGRect] = []
    private var current: [CGRect] = []
    private var recent: [CGRect] = []

    mutating func drew(_ names: [CGRect]) -> Bool {
        guard names != current else { return false }
        recent += names.filter { !recent.contains($0) }
        covered += names.filter { !covered.contains($0) }
        current = names
        return true
    }

    mutating func settle() -> Bool {
        covered = recent
        recent = current
        return covered != current
    }
}

final class WindowHider {
    private let hidden = NSHashTable<NSWindow>.weakObjects()
    private var observer: CFRunLoopObserver?
    private static let justBeforeWindowsAreDrawn: CFIndex = 1_999_999

    var isOn = false {
        didSet {
            guard isOn != oldValue else { return }
            if isOn { start() } else { stop() }
        }
    }

    deinit { stop() }

    static func showsNames(_ window: NSWindow) -> Bool {
        !(window is StripPanel || window is DockPreview || window is ShortcutFlash || window is NSSavePanel) && window.level != .statusBar
    }

    private func start() {
        observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, Self.justBeforeWindowsAreDrawn) { [weak self] _, _ in
            self?.hideShownWindows()
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    func hideShownWindows() {
        if isOn { hide(NSApp.windows) }
    }

    func hide(_ windows: [NSWindow]) {
        for window in windows where window.isVisible && !hidden.contains(window) && Self.showsNames(window) {
            window.sharingType = .none
            CaptureCover.cover(CaptureCover.wholeWindow, of: window)
            hidden.add(window)
        }
    }

    private func stop() {
        if let observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
        observer = nil
        for window in hidden.allObjects {
            window.sharingType = .readOnly
            CaptureCover.cover([], of: window)
        }
        hidden.removeAllObjects()
    }
}
