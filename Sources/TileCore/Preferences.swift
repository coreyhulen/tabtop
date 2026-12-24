// SPDX-License-Identifier: MIT

import CoreGraphics

public struct Preferences: Codable, Equatable {
    public var switchesToOpenedApps = true
    public var autoCollapsesGroups = true
    public var flashesShortcuts = true
    public var checksForUpdates = true
    public var includesPrereleases = false
    public var hidesNamesFromViewers = true
    public var defaultLayout = LayoutKind.even
    public var defaultGap: CGFloat = 0
    public var shortcuts = Shortcuts()
    public var allowsAI = true
    public var sharesTitlesWithAI = false
    public var letsAIChangeProtected = false
    public private(set) var recentColors: [TabColor] = []

    static let recentColorLimit = 6

    var newTabLayout: TabLayout {
        var layout = TabLayout(kind: defaultLayout)
        layout.gap = defaultGap
        return layout
    }

    public mutating func remember(_ color: TabColor) {
        guard color.custom != nil else { return }
        recentColors = Array(([color] + recentColors.filter { $0 != color }).prefix(Self.recentColorLimit))
    }

    func keepingPersonalChoices(of other: Preferences) -> Preferences {
        var copy = self
        copy.allowsAI = other.allowsAI
        copy.sharesTitlesWithAI = other.sharesTitlesWithAI
        copy.letsAIChangeProtected = other.letsAIChangeProtected
        copy.checksForUpdates = other.checksForUpdates
        copy.includesPrereleases = other.includesPrereleases
        copy.hidesNamesFromViewers = other.hidesNamesFromViewers
        copy.recentColors = other.recentColors
        return copy
    }

    public init() {}

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        switchesToOpenedApps = try values.decodeIfPresent(Bool.self, forKey: .switchesToOpenedApps) ?? switchesToOpenedApps
        autoCollapsesGroups = try values.decodeIfPresent(Bool.self, forKey: .autoCollapsesGroups) ?? autoCollapsesGroups
        flashesShortcuts = try values.decodeIfPresent(Bool.self, forKey: .flashesShortcuts) ?? flashesShortcuts
        checksForUpdates = try values.decodeIfPresent(Bool.self, forKey: .checksForUpdates) ?? checksForUpdates
        includesPrereleases = try values.decodeIfPresent(Bool.self, forKey: .includesPrereleases) ?? includesPrereleases
        hidesNamesFromViewers = try values.decodeIfPresent(Bool.self, forKey: .hidesNamesFromViewers) ?? hidesNamesFromViewers
        defaultLayout = try values.decodeIfPresent(LayoutKind.self, forKey: .defaultLayout) ?? defaultLayout
        defaultGap = try values.decodeIfPresent(CGFloat.self, forKey: .defaultGap) ?? defaultGap
        shortcuts = try values.decodeIfPresent(Shortcuts.self, forKey: .shortcuts) ?? shortcuts
        allowsAI = try values.decodeIfPresent(Bool.self, forKey: .allowsAI) ?? allowsAI
        sharesTitlesWithAI = try values.decodeIfPresent(Bool.self, forKey: .sharesTitlesWithAI) ?? sharesTitlesWithAI
        letsAIChangeProtected = try values.decodeIfPresent(Bool.self, forKey: .letsAIChangeProtected) ?? letsAIChangeProtected
        recentColors = try values.decodeIfPresent([TabColor].self, forKey: .recentColors) ?? recentColors
    }
}
