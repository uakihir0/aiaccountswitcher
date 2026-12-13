import Foundation

/// Minimal LCS-based line diff used for dry-run previews.
public enum LineDiff {
    public enum Line: Equatable, Sendable {
        case same(String), added(String), removed(String)
    }

    public static func diff(_ old: String, _ new: String) -> [Line] {
        let a = old.components(separatedBy: "\n")
        let b = new.components(separatedBy: "\n")
        let n = a.count, m = b.count
        var lcs = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                lcs[i][j] = a[i] == b[j] ? lcs[i + 1][j + 1] + 1 : max(lcs[i + 1][j], lcs[i][j + 1])
            }
        }
        var result: [Line] = []
        var i = 0, j = 0
        while i < n && j < m {
            if a[i] == b[j] { result.append(.same(a[i])); i += 1; j += 1 }
            else if lcs[i + 1][j] >= lcs[i][j + 1] { result.append(.removed(a[i])); i += 1 }
            else { result.append(.added(b[j])); j += 1 }
        }
        while i < n { result.append(.removed(a[i])); i += 1 }
        while j < m { result.append(.added(b[j])); j += 1 }
        return result
    }

    /// Unified-style rendering with `context` unchanged lines around changes.
    public static func render(_ old: String, _ new: String, context: Int = 2) -> String {
        let lines = diff(old, new)
        let changed = lines.indices.filter { if case .same = lines[$0] { return false } else { return true } }
        guard !changed.isEmpty else { return "(no changes)" }
        var visible = Set<Int>()
        for c in changed {
            for k in max(0, c - context)...min(lines.count - 1, c + context) { visible.insert(k) }
        }
        var out: [String] = []
        var last = -1
        for k in visible.sorted() {
            if last >= 0 && k > last + 1 { out.append("  …") }
            switch lines[k] {
            case .same(let s): out.append("  " + s)
            case .added(let s): out.append("+ " + s)
            case .removed(let s): out.append("- " + s)
            }
            last = k
        }
        return out.joined(separator: "\n")
    }
}
