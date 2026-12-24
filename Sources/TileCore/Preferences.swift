import CoreGraphics

public struct Preferences: Codable, Equatable {
    public var usesTallStrip = false
    public var switchesToOpenedApps = true
    public var defaultLayout = LayoutKind.even
    public var defaultGap: CGFloat = 0
    public var shortcuts = Shortcuts()
    public private(set) var recentColors: [TabColor] = []

    static let recentColorLimit = 6

    public var stripHeight: CGFloat { usesTallStrip ? StripLayout.tallHeight : StripLayout.compactHeight }

    var newTabLayout: TabLayout {
        var layout = TabLayout(kind: defaultLayout)
        layout.gap = defaultGap
        return layout
    }

    public mutating func remember(_ color: TabColor) {
        guard color.custom != nil else { return }
        recentColors = Array(([color] + recentColors.filter { $0 != color }).prefix(Self.recentColorLimit))
    }

    public init() {}

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        usesTallStrip = try values.decodeIfPresent(Bool.self, forKey: .usesTallStrip) ?? usesTallStrip
        switchesToOpenedApps = try values.decodeIfPresent(Bool.self, forKey: .switchesToOpenedApps) ?? switchesToOpenedApps
        defaultLayout = try values.decodeIfPresent(LayoutKind.self, forKey: .defaultLayout) ?? defaultLayout
        defaultGap = try values.decodeIfPresent(CGFloat.self, forKey: .defaultGap) ?? defaultGap
        shortcuts = try values.decodeIfPresent(Shortcuts.self, forKey: .shortcuts) ?? shortcuts
        recentColors = try values.decodeIfPresent([TabColor].self, forKey: .recentColors) ?? recentColors
    }
}
