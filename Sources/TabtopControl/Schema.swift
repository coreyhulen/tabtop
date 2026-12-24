// SPDX-License-Identifier: MIT

import Foundation

enum Schema {
    static func object(_ fields: [String: JSONValue], required: [String] = [], _ help: String? = nil) -> JSONValue {
        var schema: [String: JSONValue] = ["type": "object", "properties": .object(fields), "additionalProperties": false]
        if !required.isEmpty { schema["required"] = .array(required.map(JSONValue.string)) }
        return described(schema, help)
    }

    static func list(_ items: JSONValue, most: Int, _ help: String) -> JSONValue {
        described(["type": "array", "items": items, "minItems": 1, "maxItems": JSONValue(most)], help)
    }

    static func value(_ types: [String], _ help: String? = nil) -> JSONValue {
        var schema: [String: JSONValue] = ["type": types.count == 1 ? .string(types[0]) : .array(types.map(JSONValue.string))]
        if types.contains("string") { schema["maxLength"] = JSONValue(Command.longestText) }
        return described(schema, help)
    }

    static func choice(_ choices: [String], _ help: String? = nil) -> JSONValue {
        described(["type": "string", "enum": .array(choices.map(JSONValue.string))], help)
    }

    private static func described(_ schema: [String: JSONValue], _ help: String?) -> JSONValue {
        .object(help.map { schema.merging(["description": .string($0)]) { $1 } } ?? schema)
    }

    static func check(_ value: JSONValue, against schema: JSONValue, at place: String = "") throws {
        let name = place.isEmpty ? "The input" : place
        let types = schema["type"]?.array?.compactMap(\.string) ?? [schema["type"]?.string].compactMap { $0 }
        guard types.isEmpty || types.contains(where: { value.isA($0) }) else {
            throw ControlError.usage("\(name) must be \(types.map(word).joined(separator: " or ")).")
        }
        if let choices = schema["enum"]?.array, !choices.contains(value) {
            throw ControlError.usage("\(name) must be one of: \(choices.map(\.plain).joined(separator: ", ")).")
        }
        switch value {
        case .number(let number): guard abs(number) <= 1e10 else { throw ControlError.usage("\(name) is too large.") }
        case .string(let text):
            if let most = schema["maxLength"]?.number, Double(text.count) > most { throw ControlError.usage("\(name) is longer than \(Int(most)) characters.") }
            guard !text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else { throw ControlError.usage("\(name) contains control characters.") }
        case .array(let values):
            if let most = schema["maxItems"]?.number, Double(values.count) > most { throw ControlError.usage("\(name) has more than \(Int(most)) items.") }
            if let least = schema["minItems"]?.number, Double(values.count) < least { throw ControlError.usage("\(name) is empty.") }
            for (index, item) in values.enumerated() { try check(item, against: schema["items"] ?? .object([:]), at: "\(place)[\(index)]") }
        case .object(let fields):
            guard let known = schema["properties"]?.fields else { return }
            for key in fields.keys.sorted() where known[key] == nil {
                throw ControlError.usage("\(name) has no field “\(key.prefix(60))”. It takes: \(known.keys.sorted().joined(separator: ", ")).")
            }
            for key in schema["required"]?.array?.compactMap(\.string) ?? [] where fields[key] == nil { throw ControlError.usage("\(name) needs “\(key)”.") }
            for (key, item) in fields.sorted(by: { $0.key < $1.key }) { try check(item, against: known[key]!, at: place.isEmpty ? key : "\(place).\(key)") }
        default: break
        }
    }

    private static func word(_ type: String) -> String {
        ["string": "text", "integer": "a whole number", "number": "a number", "boolean": "true or false", "array": "a list", "object": "an object"][type] ?? type
    }
}

private extension JSONValue {
    func isA(_ type: String) -> Bool {
        switch self {
        case .string: return type == "string"
        case .number(let value): return type == "number" || type == "integer" && value == value.rounded()
        case .bool: return type == "boolean"
        case .array: return type == "array"
        case .object: return type == "object"
        case .null: return type == "null"
        }
    }
}
