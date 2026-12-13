import Foundation

/// Parsed TOML value. Tables keep their key insertion order.
public indirect enum TOMLValue: Equatable, Sendable {
    case string(String)
    case integer(Int64)
    case float(Double)
    case boolean(Bool)
    /// Offset/local date-time, date or time. Kept as the original text.
    case datetime(String)
    case array([TOMLValue])
    case table(TOMLTable)

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    public var boolValue: Bool? {
        if case .boolean(let b) = self { return b }
        return nil
    }

    public var tableValue: TOMLTable? {
        if case .table(let t) = self { return t }
        return nil
    }

    /// Serializes the value as a single-line TOML value expression.
    public var tomlRepresentation: String {
        switch self {
        case .string(let s):
            return TOMLFormat.quote(s)
        case .integer(let i):
            return String(i)
        case .float(let d):
            if d.isNaN { return "nan" }
            if d.isInfinite { return d < 0 ? "-inf" : "inf" }
            let text = String(d)
            return text.contains(".") || text.contains("e") || text.contains("E") ? text : text + ".0"
        case .boolean(let b):
            return b ? "true" : "false"
        case .datetime(let raw):
            return raw
        case .array(let items):
            return "[" + items.map(\.tomlRepresentation).joined(separator: ", ") + "]"
        case .table(let table):
            if table.keys.isEmpty { return "{}" }
            let body = table.keys.map { key in
                "\(TOMLFormat.key(key)) = \(table.values[key]!.tomlRepresentation)"
            }
            return "{ " + body.joined(separator: ", ") + " }"
        }
    }
}

public struct TOMLTable: Equatable, Sendable {
    public private(set) var keys: [String] = []
    public private(set) var values: [String: TOMLValue] = [:]

    public init() {}

    /// Tables are unordered in TOML; equality ignores key order.
    public static func == (lhs: TOMLTable, rhs: TOMLTable) -> Bool {
        lhs.values == rhs.values
    }

    public subscript(key: String) -> TOMLValue? {
        values[key]
    }

    mutating func set(_ key: String, _ value: TOMLValue) {
        if values[key] == nil { keys.append(key) }
        values[key] = value
    }

    /// Looks up a value by key path, descending through tables only.
    public func value(at path: [String]) -> TOMLValue? {
        guard let first = path.first else { return .table(self) }
        guard let value = values[first] else { return nil }
        if path.count == 1 { return value }
        guard case .table(let child) = value else { return nil }
        return child.value(at: Array(path.dropFirst()))
    }
}

public enum TOMLFormat {
    static func isBareKey(_ key: String) -> Bool {
        !key.isEmpty && key.unicodeScalars.allSatisfy { scalar in
            switch scalar {
            case "A"..."Z", "a"..."z", "0"..."9", "_", "-": return true
            default: return false
            }
        }
    }

    public static func key(_ key: String) -> String {
        isBareKey(key) ? key : quote(key)
    }

    public static func keyPath(_ path: [String]) -> String {
        path.map(key).joined(separator: ".")
    }

    /// Encodes a string as a TOML basic string.
    public static func quote(_ string: String) -> String {
        var out = "\""
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if scalar.value < 0x20 || scalar.value == 0x7F {
                    out += String(format: "\\u%04X", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }
}
