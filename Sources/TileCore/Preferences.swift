// SPDX-License-Identifier: MIT

import CoreGraphics

public struct Preferences: Codable, Equatable {
    public var switchesToOpenedApps = true
    public var flashesShortcuts = true
    public var checksForUpdates = true
    public var includesPrereleases = false
    public var hidesNamesFromViewers = true
    public var reopensChromePages = false
    public var defaultLayout = LayoutKind.even
    public var defaultGap: CGFloat = 0
    public var shortcuts = Shortcuts()
    public var allowsAI = true
    public var sharesTitlesWithAI = false
    public var letsAIChangeProtected = false

    var newTabLayout: TabLayout {
        var layout = TabLayout(kind: defaultLayout)
        layout.gap = defaultGap
        return layout
    }

    func keepingPersonalChoices(of other: Preferences) -> Preferences {
        var copy = self
        copy.allowsAI = other.allowsAI
        copy.sharesTitlesWithAI = other.sharesTitlesWithAI
        copy.letsAIChangeProtected = other.letsAIChangeProtected
        copy.checksForUpdates = other.checksForUpdates
        copy.includesPrereleases = other.includesPrereleases
        copy.hidesNamesFromViewers = other.hidesNamesFromViewers
        copy.reopensChromePages = other.reopensChromePages
        return copy
    }

    public init() {}

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        switchesToOpenedApps = try values.decodeIfPresent(Bool.self, forKey: .switchesToOpenedApps) ?? switchesToOpenedApps
        flashesShortcuts = try values.decodeIfPresent(Bool.self, forKey: .flashesShortcuts) ?? flashesShortcuts
        checksForUpdates = try values.decodeIfPresent(Bool.self, forKey: .checksForUpdates) ?? checksForUpdates
        includesPrereleases = try values.decodeIfPresent(Bool.self, forKey: .includesPrereleases) ?? includesPrereleases
        hidesNamesFromViewers = try values.decodeIfPresent(Bool.self, forKey: .hidesNamesFromViewers) ?? hidesNamesFromViewers
        reopensChromePages = try values.decodeIfPresent(Bool.self, forKey: .reopensChromePages) ?? reopensChromePages
        defaultLayout = try values.decodeIfPresent(LayoutKind.self, forKey: .defaultLayout) ?? defaultLayout
        defaultGap = try values.decodeIfPresent(CGFloat.self, forKey: .defaultGap) ?? defaultGap
        shortcuts = try values.decodeIfPresent(Shortcuts.self, forKey: .shortcuts) ?? shortcuts
        allowsAI = try values.decodeIfPresent(Bool.self, forKey: .allowsAI) ?? allowsAI
        sharesTitlesWithAI = try values.decodeIfPresent(Bool.self, forKey: .sharesTitlesWithAI) ?? sharesTitlesWithAI
        letsAIChangeProtected = try values.decodeIfPresent(Bool.self, forKey: .letsAIChangeProtected) ?? letsAIChangeProtected
    }
}
