// SPDX-License-Identifier: MIT

import CoreGraphics
import CryptoKit
import Foundation

public struct Fingerprint: Codable, Equatable {
    var titleHash: String?
    var frames: [CGRect] = []

    static func hash(_ title: String?, salt: String) -> String? {
        guard let title, !title.isEmpty else { return nil }
        let digest = SHA256.hash(data: Data((salt + title).utf8))
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    func likeness(titleHash: String?, frame: CGRect) -> Int {
        let sameTitle = self.titleHash != nil && self.titleHash == titleHash
        let sameFrame = frames.contains { Fit.close($0, frame) }
        let sameSize = frames.contains { abs($0.width - frame.width) <= 2 && abs($0.height - frame.height) <= 2 }
        return (sameTitle ? 4 : 0) + (sameFrame ? 2 : 0) + (sameSize ? 1 : 0)
    }
}

public struct WindowSlot: Codable, Equatable {
    public let number: Int
    public internal(set) var tab: TabID
    public internal(set) var window: WindowID?
    public internal(set) var area: Int?
    var last: Fingerprint?
    var floats: Bool?
    var pages: [String]?

    mutating func move(to new: TabID) {
        if new != tab { area = nil }
        tab = new
    }

    static func match(_ slots: [WindowSlot], to windows: [(id: WindowID, titleHash: String?, frame: CGRect)],
                      byEvidence: Bool) -> [Int: WindowID] {
        var free = Array(slots.filter { $0.window == nil }.sorted { $0.number < $1.number }.prefix(windows.count))
        var waiting = windows.sorted { $0.id < $1.id }
        var matches: [Int: WindowID] = [:]
        while !free.isEmpty && !waiting.isEmpty {
            var best = (slot: 0, window: 0, likeness: -1)
            for (s, slot) in free.enumerated() {
                for (w, window) in waiting.enumerated() {
                    let likeness = byEvidence ? slot.last?.likeness(titleHash: window.titleHash, frame: window.frame) ?? 0 : 0
                    if likeness > best.likeness { best = (s, w, likeness) }
                }
            }
            matches[free.remove(at: best.slot).number] = waiting.remove(at: best.window).id
        }
        return matches
    }
}
