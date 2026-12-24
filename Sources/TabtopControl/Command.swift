// SPDX-License-Identifier: MIT

import CoreGraphics
import Foundation
import TileCore

public enum ControlError: Error, Equatable {
    case usage(String), notFound(String), ambiguous(String, matches: [String]), refused(String), notRunning(String), failed(String)

    public var code: String {
        switch self {
        case .usage: return "usage"
        case .notFound: return "not_found"
        case .ambiguous: return "ambiguous"
        case .refused: return "refused"
        case .notRunning: return "not_running"
        case .failed: return "failed"
        }
    }

    public var message: String {
        switch self {
        case .usage(let text), .notFound(let text), .refused(let text), .notRunning(let text), .failed(let text): return text
        case .ambiguous(let text, let matches): return text + "\n" + matches.map { "  " + $0 }.joined(separator: "\n")
        }
    }

    public var exitCode: Int32 {
        switch self {
        case .failed: return 1
        case .usage, .notFound, .ambiguous: return 2
        case .notRunning: return 3
        case .refused: return 4
        }
    }

    public static func from(code: String, message: String) -> ControlError {
        switch code {
        case "usage": return .usage(message)
        case "not_found": return .notFound(message)
        case "ambiguous": return .ambiguous(message, matches: [])
        case "refused": return .refused(message)
        case "not_running": return .notRunning(message)
        default: return .failed(message)
        }
    }
}

public struct Parameter {
    public enum Kind: Equatable {
        case tab, group, window, app, display, color, icon, side, area, text, number, length, document, file, switchedOn, choice([String])
    }
    public enum Style { case argument, option, flag }

    public let name: String
    public let kind: Kind
    public let style: Style
    public let isRequired: Bool
    public let repeats: Bool
    public let help: String
    var retiredChoices: [String] = []

    static func argument(_ name: String, _ kind: Kind, _ help: String, isRequired: Bool = true, repeats: Bool = false) -> Parameter {
        Parameter(name: name, kind: kind, style: .argument, isRequired: isRequired, repeats: repeats, help: help)
    }

    static func option(_ name: String, _ kind: Kind, _ help: String, isRequired: Bool = false) -> Parameter {
        Parameter(name: name, kind: kind, style: .option, isRequired: isRequired, repeats: false, help: help)
    }

    static func flag(_ name: String, _ help: String) -> Parameter {
        Parameter(name: name, kind: .text, style: .flag, isRequired: false, repeats: false, help: help)
    }

    public var choices: [String] {
        switch kind {
        case .choice(let choices): return choices
        case .side: return Side.allCases.map(\.rawValue)
        case .switchedOn: return ["on", "off"]
        default: return []
        }
    }

    var usage: String {
        switch style {
        case .argument: return (isRequired ? "<\(name)>" : "[\(name)]") + (repeats ? "..." : "")
        case .option: return isRequired ? "--\(name) <\(name)>" : "[--\(name) <\(name)>]"
        case .flag: return "[--\(name)]"
        }
    }
}

struct Length: Equatable {
    let amount: CGFloat
    let isPercent: Bool

    init?(_ text: String) {
        isPercent = text.hasSuffix("%")
        guard let value = Double(isPercent ? String(text.dropLast()) : text), value.isFinite, abs(value) <= 100_000 else { return nil }
        amount = value
    }

    func points(of whole: CGFloat) -> CGFloat { (isPercent ? whole * amount / 100 : amount).rounded() }
}

public struct Answer: Equatable {
    public let result: JSONValue
    public let message: String
}

public struct Command {
    public enum Place { case app, appOrSaved, here }

    public let path: [String]
    public let summary: String
    public let parameters: [Parameter]
    public let place: Place
    public let actions: [Action.Kind]
    public let columns: [String]
    public let printsJSON: Bool
    let run: (Call) throws -> Answer

    public var name: String { path.joined(separator: " ") }
    public var changesThings: Bool { !actions.isEmpty }
    public var usage: String { (["tabtop"] + path + parameters.map(\.usage)).joined(separator: " ") }

    static let longestText = 1000

    public func check(_ arguments: [String: [String]]) throws {
        for (name, values) in arguments {
            guard let parameter = parameters.first(where: { $0.name == name }) else { throw ControlError.usage("“\(self.name)” has no “\(name)”.") }
            guard parameter.style == .flag ? values.isEmpty : parameter.repeats ? !values.isEmpty : values.count == 1 else {
                throw ControlError.usage("“\(name)” takes \(parameter.style == .flag ? "no value" : "one value").")
            }
            for value in values where parameter.kind != .document {
                guard value.count <= Self.longestText else { throw ControlError.usage("“\(name)” is longer than \(Self.longestText) characters.") }
                guard !value.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else {
                    throw ControlError.usage("“\(name)” contains control characters.")
                }
                guard parameter.choices.isEmpty || parameter.choices.contains(value) || parameter.retiredChoices.contains(value) else {
                    throw ControlError.usage("“\(value)” is not a choice for \(name). Use \(parameter.choices.joined(separator: ", ")).")
                }
                if parameter.kind == .length, Length(value) == nil { throw ControlError.usage("“\(value)” is neither a number of points nor a percentage such as 25%.") }
                if parameter.kind == .number, Double(value).map(\.isFinite) != true { throw ControlError.usage("“\(value)” is not a number.") }
            }
        }
        for parameter in parameters where parameter.isRequired && arguments[parameter.name] == nil {
            throw ControlError.usage("\(parameter.name) is missing. Usage: \(usage)")
        }
    }
}

public struct Invocation: Equatable {
    public var command: [String]
    public var arguments: [String: [String]]
    public var isJSON = false
}

public enum Parsed: Equatable {
    case run(Invocation)
    case help([String])
}

public enum CommandParser {
    public static func parse(_ words: [String], commands: [Command] = Commands.all) throws -> Parsed {
        var isJSON = false
        var wantsHelp = false
        var words = words
        let end = words.firstIndex(of: "--") ?? words.count
        for index in (0..<end).reversed() {
            if words[index] == "--json" { isJSON = true; words.remove(at: index) }
            else if ["--help", "-h"].contains(words[index]) { wantsHelp = true; words.remove(at: index) }
        }
        if words.first == "help" { wantsHelp = true; words.removeFirst() }
        guard let command = commands.filter({ words.starts(with: $0.path) }).max(by: { $0.path.count < $1.path.count }) else {
            let level = Array(words.prefix { !$0.hasPrefix("-") }.prefix(1))
            let isGroup = commands.contains { $0.path.count > 1 && $0.path[0] == level.first }
            if words.isEmpty || isGroup && (words.count == 1 || wantsHelp) { return .help(level) }
            let known = isGroup ? commands.filter { $0.path[0] == level[0] }.map { $0.path.dropFirst().joined(separator: " ") } : Help.topics(commands)
            let asked = isGroup ? words[1] : words[0]
            throw ControlError.usage("There is no “\(isGroup ? level[0] + " " : "")\(asked)” command. Known: \(known.joined(separator: ", ")).")
        }
        if wantsHelp { return .help(command.path) }
        return .run(Invocation(command: command.path, arguments: try arguments(Array(words.dropFirst(command.path.count)), of: command), isJSON: isJSON))
    }

    private static func arguments(_ words: [String], of command: Command) throws -> [String: [String]] {
        var found: [String: [String]] = [:]
        var loose: [String] = []
        var index = 0
        var takesOptions = true
        while index < words.count {
            let word = words[index]
            index += 1
            if takesOptions, word == "--" { takesOptions = false; continue }
            guard takesOptions, word.hasPrefix("--") else { loose.append(word); continue }
            let parts = word.dropFirst(2).split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard let parameter = command.parameters.first(where: { $0.style != .argument && $0.name == parts[0] }) else {
                throw ControlError.usage("“\(command.name)” has no option --\(parts[0]). Usage: \(command.usage)")
            }
            guard found[parameter.name] == nil else { throw ControlError.usage("--\(parameter.name) is given twice.") }
            if parameter.style == .flag {
                guard parts.count == 1 else { throw ControlError.usage("--\(parameter.name) takes no value.") }
                found[parameter.name] = []
            } else if parts.count == 2 {
                found[parameter.name] = [parts[1]]
            } else {
                guard index < words.count else { throw ControlError.usage("--\(parameter.name) needs a value.") }
                found[parameter.name] = [words[index]]
                index += 1
            }
        }
        var places = command.parameters.filter { $0.style == .argument }
        if !places.contains(where: \.repeats) {
            guard loose.count <= places.count else {
                throw ControlError.usage("Too many arguments. Put names with spaces in quotes. Usage: \(command.usage)")
            }
            if loose.count < places.count { places.removeAll { !$0.isRequired } }
        }
        for place in places {
            if loose.isEmpty { break }
            found[place.name] = place.repeats ? loose : [loose.removeFirst()]
            if place.repeats { loose = [] }
        }
        guard loose.isEmpty else { throw ControlError.usage("Too many arguments. Usage: \(command.usage)") }
        try command.check(found)
        return found
    }
}
