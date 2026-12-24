// SPDX-License-Identifier: MIT

import ApplicationServices

public enum AppEvent {
    case windowCreated
    case focusChanged
    case framesChanged(AXUIElement)
    case stateChanged
    case titleChanged
    case destroyed(AXUIElement)
}

public final class AppObserver {
    private let worker: AppWorker
    private let onEvent: (AppEvent) -> Void
    private var observer: AXObserver?

    static let appNotifications = [
        kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification,
        kAXWindowMovedNotification, kAXWindowResizedNotification,
        kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification,
    ]

    public init?(worker: AppWorker, onEvent: @escaping (AppEvent) -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        self.worker = worker
        self.onEvent = onEvent
        let callback: AXObserverCallback = { _, element, name, context in
            guard let context else { return }
            Unmanaged<AppObserver>.fromOpaque(context).takeUnretainedValue().receive(name as String, element)
        }
        guard AXObserverCreate(worker.pid, callback, &observer) == .success, let observer else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    private func receive(_ name: String, _ element: AXUIElement) {
        guard observer != nil else { return }
        switch name {
        case kAXWindowCreatedNotification: onEvent(.windowCreated)
        case kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification: onEvent(.focusChanged)
        case kAXWindowMovedNotification, kAXWindowResizedNotification: onEvent(.framesChanged(element))
        case kAXUIElementDestroyedNotification: onEvent(.destroyed(element))
        case kAXTitleChangedNotification: onEvent(.titleChanged)
        default: onEvent(.stateChanged)
        }
    }

    public func subscribe(completion: @escaping (Bool) -> Void) {
        guard let observer else { return completion(true) }
        let context = Unmanaged.passUnretained(self).toOpaque()
        worker.submit { [self] in
            let results = Self.appNotifications.map {
                AXObserverAddNotification(observer, worker.element, $0 as CFString, context)
            }
            let succeeded = results.allSatisfy { $0 != .cannotComplete }
            DispatchQueue.main.async { withExtendedLifetime(self) { completion(succeeded) } }
        }
    }

    public func watch(_ window: ManagedWindow, title: Bool) {
        guard let observer else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        worker.submit { [self] in
            withExtendedLifetime(self) {
                _ = AXObserverAddNotification(observer, window.element, kAXUIElementDestroyedNotification as CFString, context)
                if title {
                    _ = AXObserverAddNotification(observer, window.element, kAXTitleChangedNotification as CFString, context)
                }
            }
        }
    }

    public func stop() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard let observer else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        self.observer = nil
    }
}
