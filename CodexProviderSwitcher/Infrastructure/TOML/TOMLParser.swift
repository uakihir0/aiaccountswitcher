import Foundation

public struct TOMLParseError: Error, Equatable, Sendable, CustomStringConvertible {
    public let message: String
    public let line: Int
    public let column: Int

    public var description: String { "TOML syntax error at line \(line), column \(column): \(message)" }
}

/// How a table came into existence. Needed to decide where (and whether) new
/// keys can be inserted without producing an invalid document.
public enum TOMLTableOrigin: Equatable, Sendable {
    case root
    /// Defined by a `[header]`.
    case header
    /// Created implicitly as a parent of a deeper `[a.b.c]` header.
    case implicit
    /// Created by a dotted key (`a.b = 1`).
    case dotted
    /// Inline table (`{ ... }`) — sealed, cannot be extended.
    case inline
    /// Element of an array of tables (`[[a]]`).
    case arrayElement
}

public struct TOMLStatement: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case trivia
        case header(path: [String], isArray: Bool)
        /// `keyPath` is the path as written; `fullPath` includes the enclosing table.
        /// `valueRange` is the scalar offset range of the value expression.
        /// `inArrayTable` is true when the enclosing section belongs to `[[...]]`.
        case keyValue(keyPath: [String], fullPath: [String], valueRange: Range<Int>, inArrayTable: Bool)
    }

    public let kind: Kind
    /// Scalar offset range covering whole lines (including the trailing newline).
    public let range: Range<Int>
}

/// A parsed TOML document that retains source positions for editing.
public struct TOMLDocument: Sendable {
    public let scalars: [Unicode.Scalar]
    public let statements: [TOMLStatement]
    public let root: TOMLTable
    /// Origins of every table reachable without passing through an array.
    /// Tables nested under arrays of tables are reported as `.arrayElement`.
    public let tableOrigins: [[String]: TOMLTableOrigin]

    public var text: String {
        var s = String.UnicodeScalarView()
        s.append(contentsOf: scalars)
        return String(s)
    }

    public init(_ text: String) throws(TOMLParseError) {
        var parser = TOMLParser(text)
        let result = try parser.parseDocument()
        self.scalars = parser.scalars
        self.statements = result.statements
        self.root = result.root
        self.tableOrigins = result.origins
    }

    public func value(at path: [String]) -> TOMLValue? {
        root.value(at: path)
    }
}

// MARK: - Builder

private final class TableBuilder {
    enum Entry {
        case value(TOMLValue)
        case table(TableBuilder)
        case tableArray([TableBuilder])
    }

    var order: [String] = []
    var entries: [String: Entry] = [:]
    var origin: TOMLTableOrigin

    init(origin: TOMLTableOrigin) { self.origin = origin }

    func put(_ key: String, _ entry: Entry) {
        if entries[key] == nil { order.append(key) }
        entries[key] = entry
    }

    func build() -> TOMLTable {
        var table = TOMLTable()
        for key in order {
            switch entries[key]! {
            case .value(let v): table.set(key, v)
            case .table(let t): table.set(key, .table(t.build()))
            case .tableArray(let items): table.set(key, .array(items.map { .table($0.build()) }))
            }
        }
        return table
    }

    func collectOrigins(prefix: [String], underArray: Bool, into map: inout [[String]: TOMLTableOrigin]) {
        for key in order {
            let path = prefix + [key]
            switch entries[key]! {
            case .value(let v):
                if case .table = v { map[path] = underArray ? .arrayElement : .inline }
            case .table(let t):
                map[path] = underArray ? .arrayElement : t.origin
                t.collectOrigins(prefix: path, underArray: underArray, into: &map)
            case .tableArray(let items):
                map[path] = .arrayElement
                for item in items {
                    item.collectOrigins(prefix: path, underArray: true, into: &map)
                }
            }
        }
    }
}

// MARK: - Parser

struct TOMLParser {
    let scalars: [Unicode.Scalar]
    private var pos = 0

    init(_ text: String) {
        self.scalars = Array(text.unicodeScalars)
    }

    struct Result {
        var statements: [TOMLStatement]
        var root: TOMLTable
        var origins: [[String]: TOMLTableOrigin]
    }

    // MARK: Helpers

    private var isAtEnd: Bool { pos >= scalars.count }

    private func peek(_ offset: Int = 0) -> Unicode.Scalar? {
        let i = pos + offset
        return i < scalars.count ? scalars[i] : nil
    }

    private func error(_ message: String, at offset: Int? = nil) -> TOMLParseError {
        let target = min(offset ?? pos, scalars.count)
        var line = 1
        var column = 1
        for i in 0..<target {
            if scalars[i] == "\n" { line += 1; column = 1 } else { column += 1 }
        }
        return TOMLParseError(message: message, line: line, column: column)
    }

    private mutating func skipWhitespace() {
        while let c = peek(), c == " " || c == "\t" { pos += 1 }
    }

    private func isNewlineAhead() -> Bool {
        peek() == "\n" || (peek() == "\r" && peek(1) == "\n")
    }

    private mutating func consumeNewline() -> Bool {
        if peek() == "\n" { pos += 1; return true }
        if peek() == "\r" && peek(1) == "\n" { pos += 2; return true }
        return false
    }

    private mutating func skipComment() {
        guard peek() == "#" else { return }
        while let c = peek(), c != "\n" {
            if c == "\r" && peek(1) == "\n" { break }
            pos += 1
        }
    }

    /// Skips whitespace, newlines and comments (inside arrays / inline tables).
    private mutating func skipWhitespaceCommentsNewlines() {
        while true {
            skipWhitespace()
            if peek() == "#" { skipComment() }
            if !consumeNewline() { return }
        }
    }

    /// After a header or key/value: optional whitespace + comment, then newline or EOF.
    private mutating func expectLineEnd() throws(TOMLParseError) {
        skipWhitespace()
        skipComment()
        if isAtEnd { return }
        if !consumeNewline() {
            throw error("Expected end of line")
        }
    }

    // MARK: Document

    mutating func parseDocument() throws(TOMLParseError) -> Result {
        let root = TableBuilder(origin: .root)
        var current = root
        var currentPath: [String] = []
        var currentIsArrayTable = false
        var statements: [TOMLStatement] = []

        while !isAtEnd {
            let start = pos
            skipWhitespace()
            if isAtEnd {
                statements.append(TOMLStatement(kind: .trivia, range: start..<pos))
                break
            }
            if peek() == "#" {
                skipComment()
                try expectLineEnd()
                statements.append(TOMLStatement(kind: .trivia, range: start..<pos))
                continue
            }
            if consumeNewline() {
                statements.append(TOMLStatement(kind: .trivia, range: start..<pos))
                continue
            }
            if peek() == "[" {
                let isArray = peek(1) == "["
                pos += isArray ? 2 : 1
                skipWhitespace()
                let path = try parseKeyPath()
                skipWhitespace()
                if isArray {
                    guard peek() == "]", peek(1) == "]" else { throw error("Expected ']]'") }
                    pos += 2
                } else {
                    guard peek() == "]" else { throw error("Expected ']'") }
                    pos += 1
                }
                try expectLineEnd()
                let headerStart = start
                if isArray {
                    current = try openArrayTable(root: root, path: path, at: headerStart)
                } else {
                    current = try openTable(root: root, path: path, at: headerStart)
                }
                currentPath = path
                currentIsArrayTable = isArray || pathCrossesArray(root: root, path: path)
                statements.append(TOMLStatement(kind: .header(path: path, isArray: isArray), range: start..<pos))
                continue
            }

            let keyStart = pos
            let keyPath = try parseKeyPath()
            skipWhitespace()
            guard peek() == "=" else { throw error("Expected '=' after key") }
            pos += 1
            skipWhitespace()
            let valueStart = pos
            let value = try parseValue()
            let valueEnd = pos
            try expectLineEnd()
            try insert(value: value, keyPath: keyPath, into: current, at: keyStart)
            statements.append(TOMLStatement(
                kind: .keyValue(
                    keyPath: keyPath,
                    fullPath: currentPath + keyPath,
                    valueRange: valueStart..<valueEnd,
                    inArrayTable: currentIsArrayTable
                ),
                range: start..<pos
            ))
        }

        var origins: [[String]: TOMLTableOrigin] = [[]: .root]
        root.collectOrigins(prefix: [], underArray: false, into: &origins)
        return Result(statements: statements, root: root.build(), origins: origins)
    }

    private func pathCrossesArray(root: TableBuilder, path: [String]) -> Bool {
        var node = root
        for key in path {
            switch node.entries[key] {
            case .table(let t): node = t
            case .tableArray:
                return true
            default: return false
            }
        }
        return false
    }

    /// Walks to the parent of the last header key, creating implicit tables.
    private func descend(root: TableBuilder, through keys: ArraySlice<String>, at offset: Int) throws(TOMLParseError) -> TableBuilder {
        var node = root
        for key in keys {
            switch node.entries[key] {
            case nil:
                let child = TableBuilder(origin: .implicit)
                node.put(key, .table(child))
                node = child
            case .table(let t):
                node = t
            case .tableArray(let items):
                node = items.last!
            case .value(let v):
                if case .table = v {
                    throw error("Cannot extend inline table '\(key)'", at: offset)
                }
                throw error("Key '\(key)' is already defined as a value", at: offset)
            }
        }
        return node
    }

    private func openTable(root: TableBuilder, path: [String], at offset: Int) throws(TOMLParseError) -> TableBuilder {
        let parent = try descend(root: root, through: path.dropLast(), at: offset)
        let key = path.last!
        switch parent.entries[key] {
        case nil:
            let t = TableBuilder(origin: .header)
            parent.put(key, .table(t))
            return t
        case .table(let t):
            switch t.origin {
            case .implicit:
                t.origin = .header
                return t
            case .header, .root, .arrayElement:
                throw error("Table '\(TOMLFormat.keyPath(path))' is defined more than once", at: offset)
            case .dotted:
                throw error("Table '\(TOMLFormat.keyPath(path))' was already defined by dotted keys", at: offset)
            case .inline:
                throw error("Cannot redefine inline table '\(TOMLFormat.keyPath(path))'", at: offset)
            }
        case .tableArray:
            throw error("'\(TOMLFormat.keyPath(path))' is an array of tables", at: offset)
        case .value:
            throw error("Key '\(TOMLFormat.keyPath(path))' is already defined as a value", at: offset)
        }
    }

    private func openArrayTable(root: TableBuilder, path: [String], at offset: Int) throws(TOMLParseError) -> TableBuilder {
        let parent = try descend(root: root, through: path.dropLast(), at: offset)
        let key = path.last!
        let element = TableBuilder(origin: .arrayElement)
        switch parent.entries[key] {
        case nil:
            parent.put(key, .tableArray([element]))
        case .tableArray(var items):
            items.append(element)
            parent.put(key, .tableArray(items))
        default:
            throw error("'\(TOMLFormat.keyPath(path))' is not an array of tables", at: offset)
        }
        return element
    }

    private func insert(value: TOMLValue, keyPath: [String], into table: TableBuilder, at offset: Int) throws(TOMLParseError) {
        var node = table
        for key in keyPath.dropLast() {
            switch node.entries[key] {
            case nil:
                let child = TableBuilder(origin: .dotted)
                node.put(key, .table(child))
                node = child
            case .table(let t):
                if t.origin == .header {
                    throw error("Cannot add dotted keys to table '\(key)' defined by a header", at: offset)
                }
                node = t
            case .tableArray:
                throw error("Cannot add dotted keys to array of tables '\(key)'", at: offset)
            case .value(let v):
                if case .table = v {
                    throw error("Cannot extend inline table '\(key)'", at: offset)
                }
                throw error("Key '\(key)' is already defined as a value", at: offset)
            }
        }
        let last = keyPath.last!
        if node.entries[last] != nil {
            throw error("Duplicate key '\(TOMLFormat.keyPath(keyPath))'", at: offset)
        }
        node.put(last, .value(value))
    }

    // MARK: Keys

    private mutating func parseKeyPath() throws(TOMLParseError) -> [String] {
        var path = [try parseSimpleKey()]
        while true {
            let save = pos
            skipWhitespace()
            if peek() == "." {
                pos += 1
                skipWhitespace()
                path.append(try parseSimpleKey())
            } else {
                pos = save
                return path
            }
        }
    }

    private mutating func parseSimpleKey() throws(TOMLParseError) -> String {
        guard let c = peek() else { throw error("Expected key") }
        if c == "\"" {
            if peek(1) == "\"" && peek(2) == "\"" { throw error("Multi-line strings cannot be keys") }
            return try parseBasicString()
        }
        if c == "'" {
            if peek(1) == "'" && peek(2) == "'" { throw error("Multi-line strings cannot be keys") }
            return try parseLiteralString()
        }
        let start = pos
        while let s = peek(), Self.isBareKeyScalar(s) { pos += 1 }
        if pos == start { throw error("Invalid key") }
        return Self.string(scalars[start..<pos])
    }

    private static func isBareKeyScalar(_ s: Unicode.Scalar) -> Bool {
        switch s {
        case "A"..."Z", "a"..."z", "0"..."9", "_", "-": return true
        default: return false
        }
    }

    private static func string(_ slice: ArraySlice<Unicode.Scalar>) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: slice)
        return String(view)
    }

    // MARK: Values

    private mutating func parseValue() throws(TOMLParseError) -> TOMLValue {
        guard let c = peek() else { throw error("Expected value") }
        switch c {
        case "\"":
            if peek(1) == "\"" && peek(2) == "\"" { return .string(try parseMultilineBasicString()) }
            return .string(try parseBasicString())
        case "'":
            if peek(1) == "'" && peek(2) == "'" { return .string(try parseMultilineLiteralString()) }
            return .string(try parseLiteralString())
        case "[":
            return try parseArray()
        case "{":
            return try parseInlineTable()
        case "t":
            if match("true") { return .boolean(true) }
        case "f":
            if match("false") { return .boolean(false) }
        default:
            break
        }
        return try parseNumberOrDate()
    }

    private mutating func match(_ word: String) -> Bool {
        let w = Array(word.unicodeScalars)
        guard pos + w.count <= scalars.count, Array(scalars[pos..<pos + w.count]) == w else { return false }
        if let next = peek(w.count), Self.isBareKeyScalar(next) { return false }
        pos += w.count
        return true
    }

    private mutating func parseArray() throws(TOMLParseError) -> TOMLValue {
        pos += 1 // [
        var items: [TOMLValue] = []
        while true {
            skipWhitespaceCommentsNewlines()
            if peek() == "]" { pos += 1; return .array(items) }
            if isAtEnd { throw error("Unterminated array") }
            items.append(try parseValue())
            skipWhitespaceCommentsNewlines()
            if peek() == "," { pos += 1; continue }
            if peek() == "]" { pos += 1; return .array(items) }
            throw error("Expected ',' or ']' in array")
        }
    }

    private mutating func parseInlineTable() throws(TOMLParseError) -> TOMLValue {
        let start = pos
        pos += 1 // {
        let table = TableBuilder(origin: .inline)
        // Newlines / trailing commas are accepted (TOML 1.1) to avoid rejecting
        // documents that Codex itself accepts.
        skipWhitespaceCommentsNewlines()
        if peek() == "}" { pos += 1; return .table(table.build()) }
        while true {
            skipWhitespaceCommentsNewlines()
            if peek() == "}" { pos += 1; break }
            let keyOffset = pos
            let keyPath = try parseKeyPath()
            skipWhitespace()
            guard peek() == "=" else { throw error("Expected '=' in inline table") }
            pos += 1
            skipWhitespace()
            let value = try parseValue()
            try insertInline(value: value, keyPath: keyPath, into: table, at: keyOffset)
            skipWhitespaceCommentsNewlines()
            if peek() == "," { pos += 1; continue }
            if peek() == "}" { pos += 1; break }
            if isAtEnd { throw error("Unterminated inline table", at: start) }
            throw error("Expected ',' or '}' in inline table")
        }
        return .table(table.build())
    }

    private func insertInline(value: TOMLValue, keyPath: [String], into table: TableBuilder, at offset: Int) throws(TOMLParseError) {
        var node = table
        for key in keyPath.dropLast() {
            switch node.entries[key] {
            case nil:
                let child = TableBuilder(origin: .inline)
                node.put(key, .table(child))
                node = child
            case .table(let t):
                node = t
            default:
                throw error("Key '\(key)' is already defined", at: offset)
            }
        }
        let last = keyPath.last!
        if node.entries[last] != nil { throw error("Duplicate key '\(last)'", at: offset) }
        node.put(last, .value(value))
    }

    // MARK: Strings

    private mutating func parseBasicString() throws(TOMLParseError) -> String {
        let start = pos
        pos += 1
        var out = String.UnicodeScalarView()
        while true {
            guard let c = peek() else { throw error("Unterminated string", at: start) }
            if c == "\n" || c == "\r" { throw error("Newline in basic string") }
            pos += 1
            if c == "\"" { return String(out) }
            if c == "\\" {
                out.append(try parseEscape())
            } else {
                out.append(c)
            }
        }
    }

    private mutating func parseEscape() throws(TOMLParseError) -> Unicode.Scalar {
        guard let e = peek() else { throw error("Invalid escape") }
        pos += 1
        switch e {
        case "b": return "\u{08}"
        case "t": return "\t"
        case "n": return "\n"
        case "f": return "\u{0C}"
        case "r": return "\r"
        case "e": return "\u{1B}"
        case "\"": return "\""
        case "\\": return "\\"
        case "x": return try parseHexScalar(length: 2)
        case "u": return try parseHexScalar(length: 4)
        case "U": return try parseHexScalar(length: 8)
        default: throw error("Invalid escape '\\\(e)'", at: pos - 2)
        }
    }

    private mutating func parseHexScalar(length: Int) throws(TOMLParseError) -> Unicode.Scalar {
        guard pos + length <= scalars.count else { throw error("Invalid unicode escape") }
        let hex = Self.string(scalars[pos..<pos + length])
        guard let value = UInt32(hex, radix: 16), let scalar = Unicode.Scalar(value) else {
            throw error("Invalid unicode escape")
        }
        pos += length
        return scalar
    }

    private mutating func parseLiteralString() throws(TOMLParseError) -> String {
        let start = pos
        pos += 1
        let contentStart = pos
        while true {
            guard let c = peek() else { throw error("Unterminated string", at: start) }
            if c == "\n" || c == "\r" { throw error("Newline in literal string") }
            if c == "'" {
                let s = Self.string(scalars[contentStart..<pos])
                pos += 1
                return s
            }
            pos += 1
        }
    }

    private mutating func parseMultilineBasicString() throws(TOMLParseError) -> String {
        let start = pos
        pos += 3
        _ = consumeNewline()
        var out = String.UnicodeScalarView()
        while true {
            guard let c = peek() else { throw error("Unterminated multi-line string", at: start) }
            if c == "\"" && peek(1) == "\"" && peek(2) == "\"" {
                // Up to two additional quotes may precede the closing delimiter.
                var extra = 0
                while peek(3 + extra) == "\"" && extra < 2 { extra += 1 }
                for _ in 0..<extra { out.append("\"") }
                pos += 3 + extra
                return String(out)
            }
            if c == "\\" {
                // Line-ending backslash trims whitespace and newlines.
                var look = pos + 1
                while look < scalars.count, scalars[look] == " " || scalars[look] == "\t" { look += 1 }
                if look < scalars.count, scalars[look] == "\n" || (scalars[look] == "\r" && look + 1 < scalars.count && scalars[look + 1] == "\n") {
                    pos = look
                    while let w = peek(), w == " " || w == "\t" || w == "\n" || w == "\r" { pos += 1 }
                    continue
                }
                pos += 1
                out.append(try parseEscape())
                continue
            }
            pos += 1
            out.append(c)
        }
    }

    private mutating func parseMultilineLiteralString() throws(TOMLParseError) -> String {
        let start = pos
        pos += 3
        _ = consumeNewline()
        let contentStart = pos
        while true {
            guard let c = peek() else { throw error("Unterminated multi-line string", at: start) }
            if c == "'" && peek(1) == "'" && peek(2) == "'" {
                var extra = 0
                while peek(3 + extra) == "'" && extra < 2 { extra += 1 }
                let s = Self.string(scalars[contentStart..<(pos + extra)])
                pos += 3 + extra
                return s
            }
            pos += 1
        }
    }

    // MARK: Numbers & dates

    private mutating func parseNumberOrDate() throws(TOMLParseError) -> TOMLValue {
        let start = pos
        while let c = peek(), Self.isValueTokenScalar(c) { pos += 1 }
        // Date and time may be separated by a single space: 1979-05-27 07:32:00
        if Self.looksLikeDate(scalars[start..<pos]), peek() == " ",
           let d1 = peek(1), let d2 = peek(2), Self.isDigit(d1), Self.isDigit(d2), peek(3) == ":" {
            pos += 1
            while let c = peek(), Self.isValueTokenScalar(c) { pos += 1 }
        }
        let token = Self.string(scalars[start..<pos])
        if token.isEmpty { throw error("Expected value") }

        if let v = Self.parseSpecialFloat(token) { return .float(v) }
        if Self.looksLikeDate(scalars[start..<pos]) || token.contains(":") {
            guard Self.isValidDateTime(token) else { throw error("Invalid date/time '\(token)'", at: start) }
            return .datetime(token)
        }
        if let i = Self.parseInteger(token) { return .integer(i) }
        if let d = Self.parseFloat(token) { return .float(d) }
        throw error("Invalid value '\(token)'", at: start)
    }

    private static func isDigit(_ s: Unicode.Scalar) -> Bool { ("0"..."9").contains(s) }

    private static func isValueTokenScalar(_ s: Unicode.Scalar) -> Bool {
        switch s {
        case "A"..."Z", "a"..."z", "0"..."9", "_", "-", "+", ".", ":": return true
        default: return false
        }
    }

    private static func looksLikeDate(_ s: ArraySlice<Unicode.Scalar>) -> Bool {
        let a = Array(s)
        guard a.count >= 10 else { return false }
        return a[0..<4].allSatisfy(isDigit) && a[4] == "-" && a[5..<7].allSatisfy(isDigit) && a[7] == "-" && a[8..<10].allSatisfy(isDigit)
    }

    private static func isValidDateTime(_ token: String) -> Bool {
        let patterns = [
            #"^\d{4}-\d{2}-\d{2}$"#,
            #"^\d{2}:\d{2}(:\d{2}(\.\d+)?)?$"#,
            #"^\d{4}-\d{2}-\d{2}[Tt ]\d{2}:\d{2}(:\d{2}(\.\d+)?)?([Zz]|[+-]\d{2}:\d{2})?$"#,
        ]
        return patterns.contains { token.range(of: $0, options: .regularExpression) != nil }
    }

    private static func parseSpecialFloat(_ token: String) -> Double? {
        switch token {
        case "inf", "+inf": return .infinity
        case "-inf": return -.infinity
        case "nan", "+nan", "-nan": return .nan
        default: return nil
        }
    }

    /// Validates underscores: each must be between two digits.
    private static func stripUnderscores(_ body: Substring, isDigit: (Character) -> Bool) -> String? {
        var out = ""
        var previousWasDigit = false
        let chars = Array(body)
        for (i, ch) in chars.enumerated() {
            if ch == "_" {
                guard previousWasDigit, i + 1 < chars.count, isDigit(chars[i + 1]) else { return nil }
                previousWasDigit = false
                continue
            }
            guard isDigit(ch) else { return nil }
            out.append(ch)
            previousWasDigit = true
        }
        return out.isEmpty ? nil : out
    }

    private static func parseInteger(_ token: String) -> Int64? {
        let prefixes: [(String, Int, (Character) -> Bool)] = [
            ("0x", 16, { $0.isHexDigit }),
            ("0o", 8, { ("0"..."7").contains($0) }),
            ("0b", 2, { $0 == "0" || $0 == "1" }),
        ]
        for (prefix, radix, check) in prefixes where token.hasPrefix(prefix) {
            guard let digits = stripUnderscores(token.dropFirst(2), isDigit: check) else { return nil }
            return Int64(digits, radix: radix)
        }
        var body = Substring(token)
        var sign = ""
        if body.first == "+" || body.first == "-" {
            sign = body.first == "-" ? "-" : ""
            body = body.dropFirst()
        }
        guard let digits = stripUnderscores(body, isDigit: { $0.isASCII && $0.isNumber }) else { return nil }
        if digits.count > 1 && digits.hasPrefix("0") { return nil }
        return Int64(sign + digits)
    }

    private static func parseFloat(_ token: String) -> Double? {
        let pattern = #"^[+-]?(0|[1-9](_?[0-9])*)((\.[0-9](_?[0-9])*)([eE][+-]?[0-9](_?[0-9])*)?|[eE][+-]?[0-9](_?[0-9])*)$"#
        guard token.range(of: pattern, options: .regularExpression) != nil else { return nil }
        return Double(token.replacingOccurrences(of: "_", with: ""))
    }
}
