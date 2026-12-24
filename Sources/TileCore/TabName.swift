// SPDX-License-Identifier: MIT

import Foundation

public enum TabName {
    public static let separator = " / "

    public static func short(_ app: String) -> String {
        for maker in ["Google ", "Microsoft "] where app.hasPrefix(maker) && app.count > maker.count {
            return String(app.dropFirst(maker.count))
        }
        return app
    }

    public static func full(_ apps: [String]) -> String {
        apps.isEmpty ? Tab.defaultName : apps.joined(separator: separator)
    }

    public static func fitting(_ apps: [String], fits: (String) -> Bool) -> String {
        let all = full(apps)
        guard apps.count > 1, !fits(all) else { return all }
        for kept in stride(from: apps.count - 1, to: 1, by: -1) {
            let text = "\(full(Array(apps.prefix(kept)))) +\(apps.count - kept)"
            if fits(text) { return text }
        }
        return "\(apps[0]) +\(apps.count - 1)"
    }
}
