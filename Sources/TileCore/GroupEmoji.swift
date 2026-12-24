// SPDX-License-Identifier: MIT

public enum GroupEmoji {
    public static let all = [
        "🦅", "🐺", "🐻", "🦊", "🐗", "🦌", "🦬", "🐍", "🦉", "🦂", "🐢", "🦈", "🐊", "🦎", "🐝",
        "🐙", "🌲", "🌵", "🍄", "🍁", "🌻", "🔥", "🌊", "🌙", "🌋", "🧭", "⛺", "🎒", "🥾", "🪓",
        "🔦", "🪵", "🪢", "🎯", "🚀", "🛰️", "🚁", "🚙", "🛶", "⚓", "🔭", "📡", "🔋", "🧰", "🔧",
        "🧲", "💎", "🎲", "🎸", "🥁", "🏆", "🏹", "🪂", "🛹", "☕", "🌶️", "🥑", "🍕", "🥨", "🍉",
    ]

    static func random(avoiding used: [String]) -> String {
        (all.filter { !used.contains($0) }.randomElement() ?? all.randomElement())!
    }
}
