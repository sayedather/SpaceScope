import Foundation

public enum ReleaseSupport {
    public static func version(_ text: String) -> [Int]? {
        let value = text.hasPrefix("v") ? String(text.dropFirst()) : text
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }) else { return nil }
        let numbers = parts.compactMap { Int($0) }
        return numbers.count == 3 ? numbers : nil
    }
    public static func newer(_ release: String, than installed: String) -> Bool {
        guard let a = version(release), let b = version(installed) else { return false }
        return b.lexicographicallyPrecedes(a)
    }
    public static func repository(_ text: String) -> String? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = clean.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ $0 != "." && $0 != ".." && $0.range(of: "^[A-Za-z0-9_.-]+$", options: .regularExpression) != nil }) else { return nil }
        return clean
    }
    public static func csv(_ rows: [[String]]) -> String {
        rows.map { row in row.map { value in
            // Guard spreadsheet formula injection in file names and paths.
            let first = value.drop(while: { $0.isWhitespace }).first
            let unsafe = first.map { "=+-@".contains($0) } ?? false
            let cleaned = (unsafe || value.hasPrefix("\t") || value.hasPrefix("\r") || value.hasPrefix("\n") ? "'" : "") + value
            return "\"" + cleaned.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }.joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }
}
public struct CleanupRecord: Identifiable, Codable, Sendable {
    public var id = UUID()
    public var date: Date = Date()
    public let action: String
    public let target: String
    public let outcome: String
    public let estimatedBytes: Int64?
    public let detail: String
    public init(action: String, target: String, outcome: String, estimatedBytes: Int64? = nil, detail: String = "") {
        self.action=action; self.target=target; self.outcome=outcome; self.estimatedBytes=estimatedBytes; self.detail=detail
    }
    public static func estimated(_ records: [Self], outcome: String) -> Int64 {
        records.filter { $0.outcome == outcome }.reduce(0) { $0 + max(0, $1.estimatedBytes ?? 0) }
    }
}
