import Foundation

public enum TOMLEditError: Error, Equatable, Sendable, CustomStringConvertible {
    case invalidValue(String)
    /// The key exists but is defined in a structure that cannot be edited safely
    /// (inline table, array of tables, or a non-table parent).
    case unsupportedStructure(path: String, reason: String)
    case resultInvalid(String)

    public var description: String {
        switch self {
        case .invalidValue(let v): return "Invalid TOML value: \(v)"
        case .unsupportedStructure(let path, let reason): return "Cannot edit '\(path)': \(reason)"
        case .resultInvalid(let message): return "Edit produced invalid TOML: \(message)"
        }
    }
}

/// Format-preserving TOML editor.
///
/// Only the targeted key/value lines are touched; comments, unknown keys,
/// ordering and table layout are kept byte-for-byte.
public struct TOMLEditor: Sendable {
    public private(set) var document: TOMLDocument

    public var text: String { document.text }

    public init(text: String) throws(TOMLParseError) {
        self.document = try TOMLDocument(text)
    }

    public func value(at path: [String]) -> TOMLValue? {
        document.value(at: path)
    }

    // MARK: Public operations

    /// Sets `path` to `rawValue` (a TOML value expression such as `"x"` or `true`).
    public mutating func set(_ path: [String], rawValue: String) throws(TOMLEditError) {
        precondition(!path.isEmpty)
        try Self.validateRawValue(rawValue)

        if let index = statementIndex(for: path) {
            guard case .keyValue(_, _, let valueRange, _) = document.statements[index].kind else { return }
            if Self.string(document.scalars[valueRange]) == rawValue { return }
            try replace(range: valueRange, with: rawValue)
            return
        }
        if document.value(at: path) != nil {
            throw .unsupportedStructure(path: TOMLFormat.keyPath(path), reason: "defined inside an inline table or array")
        }
        try checkAncestorsEditable(path)

        let tablePath = Array(path.dropLast())
        let key = path.last!

        if tablePath.isEmpty {
            try insert(line: "\(TOMLFormat.key(key)) = \(rawValue)", at: insertionOffset(forSectionHeaderIndex: nil))
            return
        }

        switch document.tableOrigins[tablePath] {
        case .header:
            let header = headerIndex(for: tablePath)!
            try insert(line: "\(TOMLFormat.key(key)) = \(rawValue)", at: insertionOffset(forSectionHeaderIndex: header))
        case .dotted, .implicit, .root:
            // Insert as a dotted key into the closest section that owns the table.
            var ancestor = tablePath
            while !ancestor.isEmpty, document.tableOrigins[ancestor] != .header {
                ancestor.removeLast()
            }
            let relative = Array(path.dropFirst(ancestor.count))
            let header = ancestor.isEmpty ? nil : headerIndex(for: ancestor)
            try insert(line: "\(TOMLFormat.keyPath(relative)) = \(rawValue)", at: insertionOffset(forSectionHeaderIndex: header))
        case .inline, .arrayElement:
            throw .unsupportedStructure(path: TOMLFormat.keyPath(path), reason: "parent is an inline table or array of tables")
        case nil:
            try appendTable(tablePath, line: "\(TOMLFormat.key(key)) = \(rawValue)")
        }
    }

    /// Sets a string value.
    public mutating func set(_ path: [String], string: String) throws(TOMLEditError) {
        try set(path, rawValue: TOMLFormat.quote(string))
    }

    /// Removes the key/value line for `path`. Removing a missing key is a no-op.
    public mutating func remove(_ path: [String]) throws(TOMLEditError) {
        if let index = statementIndex(for: path) {
            let range = document.statements[index].range
            try replace(range: range, with: "")
            return
        }
        if document.value(at: path) != nil {
            throw .unsupportedStructure(path: TOMLFormat.keyPath(path), reason: "defined inside an inline table, array or as a table")
        }
    }

    /// Sets (`rawValue != nil`) or removes (`nil`) a key.
    public mutating func apply(_ path: [String], rawValue: String?) throws(TOMLEditError) {
        if let rawValue { try set(path, rawValue: rawValue) } else { try remove(path) }
    }

    // MARK: Lookup

    private func statementIndex(for path: [String]) -> Int? {
        document.statements.firstIndex { statement in
            if case .keyValue(_, let fullPath, _, let inArray) = statement.kind {
                return !inArray && fullPath == path
            }
            return false
        }
    }

    private func headerIndex(for path: [String]) -> Int? {
        document.statements.firstIndex { statement in
            if case .header(let p, let isArray) = statement.kind { return !isArray && p == path }
            return false
        }
    }

    private func checkAncestorsEditable(_ path: [String]) throws(TOMLEditError) {
        for length in 1..<path.count {
            let prefix = Array(path.prefix(length))
            if let origin = document.tableOrigins[prefix] {
                if origin == .inline || origin == .arrayElement {
                    throw .unsupportedStructure(path: TOMLFormat.keyPath(path), reason: "'\(TOMLFormat.keyPath(prefix))' is an inline table or array of tables")
                }
            } else if document.value(at: prefix) != nil {
                throw .unsupportedStructure(path: TOMLFormat.keyPath(path), reason: "'\(TOMLFormat.keyPath(prefix))' is not a table")
            }
        }
    }

    // MARK: Insertion points

    private var newline: String {
        let s = document.scalars
        if let i = s.firstIndex(of: "\n"), i > 0, s[i - 1] == "\r" { return "\r\n" }
        return "\n"
    }

    /// Offset right after the last key/value in the section starting at
    /// `headerIndex` (nil = root section).
    private func insertionOffset(forSectionHeaderIndex headerIndex: Int?) -> Int {
        let statements = document.statements
        let begin = (headerIndex ?? -1) + 1
        var end = statements.count
        for i in begin..<statements.count {
            if case .header = statements[i].kind { end = i; break }
        }
        if let lastKV = (begin..<end).last(where: {
            if case .keyValue = statements[$0].kind { return true }
            return false
        }) {
            return statements[lastKV].range.upperBound
        }
        if let headerIndex { return statements[headerIndex].range.upperBound }
        // Root without keys: insert before the comment block attached to the first header.
        guard end < statements.count else { return document.scalars.count }
        var offset = statements[end].range.lowerBound
        var i = end - 1
        while i >= 0, case .trivia = statements[i].kind, !isBlank(statements[i]) {
            offset = statements[i].range.lowerBound
            i -= 1
        }
        return offset
    }

    private func isBlank(_ statement: TOMLStatement) -> Bool {
        document.scalars[statement.range].allSatisfy { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" }
    }

    private mutating func insert(line: String, at offset: Int) throws(TOMLEditError) {
        var text = line + newline
        if offset > 0, document.scalars[offset - 1] != "\n" {
            text = newline + text
        }
        try replace(range: offset..<offset, with: text)
    }

    private mutating func appendTable(_ tablePath: [String], line: String) throws(TOMLEditError) {
        let scalars = document.scalars
        var prefix = ""
        if let last = scalars.last, last != "\n" { prefix += newline }
        if !scalars.isEmpty {
            // Keep one blank line between sections.
            let endsWithBlank = scalars.count >= 2 && scalars[scalars.count - 1] == "\n" && (scalars[scalars.count - 2] == "\n" || (scalars.count >= 3 && scalars[scalars.count - 2] == "\r" && scalars[scalars.count - 3] == "\n"))
            if !endsWithBlank { prefix += newline }
        }
        let text = prefix + "[\(TOMLFormat.keyPath(tablePath))]" + newline + line + newline
        try replace(range: scalars.count..<scalars.count, with: text)
    }

    // MARK: Mutation

    private mutating func replace(range: Range<Int>, with replacement: String) throws(TOMLEditError) {
        var scalars = document.scalars
        scalars.replaceSubrange(range, with: Array(replacement.unicodeScalars))
        let newText = Self.string(scalars[...])
        do {
            document = try TOMLDocument(newText)
        } catch {
            throw .resultInvalid(error.description)
        }
    }

    private static func validateRawValue(_ raw: String) throws(TOMLEditError) {
        if raw.contains("\n") || raw.contains("\r") { throw .invalidValue(raw) }
        guard let doc = try? TOMLDocument("v = \(raw)\n"), doc.value(at: ["v"]) != nil else {
            throw .invalidValue(raw)
        }
    }

    private static func string(_ slice: ArraySlice<Unicode.Scalar>) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: slice)
        return String(view)
    }
}
