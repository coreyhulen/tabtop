// SPDX-License-Identifier: MIT

import ApplicationServices

@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

enum AX {
    static func setGlobalTimeout(_ seconds: Float) {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), seconds)
    }

    static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var out: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &out) == .success ? out : nil
    }

    static func values(_ element: AXUIElement, _ names: [String]) -> [CFTypeRef]? {
        var out: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, names as CFArray, [], &out) == .success,
              let list = out as? [CFTypeRef], list.count == names.count else { return nil }
        return list
    }

    static func bool(_ element: AXUIElement, _ name: String) -> Bool {
        (value(element, name) as? Bool) ?? false
    }

    static func isSettable(_ element: AXUIElement, _ name: String) -> Bool {
        var settable: DarwinBoolean = true
        return AXUIElementIsAttributeSettable(element, name as CFString, &settable) != .success || settable.boolValue
    }

    static func windows(_ app: AXUIElement) -> [AXUIElement]? {
        var out: CFTypeRef?
        switch AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &out) {
        case .success: return (out as? [AXUIElement]) ?? []
        case .noValue: return []
        default: return nil
        }
    }

    static func child(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let raw = value(element, name), CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }

    static func children(_ element: AXUIElement) -> [AXUIElement] { value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] }

    static func menuItems(_ menu: AXUIElement) -> [NewWindowMenu.Item<AXUIElement>] {
        children(menu).map { item in
            NewWindowMenu.Item(element: item, title: value(item, kAXTitleAttribute) as? String ?? "",
                               key: value(item, kAXMenuItemCmdCharAttribute) as? String,
                               modifiers: value(item, kAXMenuItemCmdModifiersAttribute) as? Int ?? 0,
                               isEnabled: bool(item, kAXEnabledAttribute)) { children(item).flatMap(menuItems) }
        }
    }

    static func windowID(_ window: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        return _AXUIElementGetWindow(window, &id) == .success && id != 0 ? id : nil
    }

    static func point(_ raw: CFTypeRef?) -> CGPoint? {
        guard let raw, CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(raw as! AXValue, .cgPoint, &point) ? point : nil
    }

    static func size(_ raw: CFTypeRef?) -> CGSize? {
        guard let raw, CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(raw as! AXValue, .cgSize, &size) ? size : nil
    }

    static func position(_ window: AXUIElement) -> CGPoint? { point(value(window, kAXPositionAttribute)) }

    static func frame(_ window: AXUIElement) -> CGRect? {
        guard let list = values(window, [kAXPositionAttribute, kAXSizeAttribute]),
              let origin = point(list[0]), let size = size(list[1]) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    static func setPosition(_ window: AXUIElement, _ point: CGPoint) -> AXError {
        var point = point
        guard let value = AXValueCreate(.cgPoint, &point) else { return .failure }
        return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
    }

    static func setSize(_ window: AXUIElement, _ size: CGSize) -> AXError {
        var size = size
        guard let value = AXValueCreate(.cgSize, &size) else { return .failure }
        return AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
    }

    static func setBool(_ element: AXUIElement, _ name: String, _ value: Bool) {
        AXUIElementSetAttributeValue(element, name as CFString, (value ? kCFBooleanTrue : kCFBooleanFalse)!)
    }
}
