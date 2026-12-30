import Foundation

/// What the client did in the last ten minutes, kept in memory and handed out only with a fault report or on its own
/// page. Nothing is kept for nobody: without a signed-in account (`setScope`) nothing is recorded, and another one
/// starts empty.
@MainActor public final class DiagnosticsLog {
    private let client: String
    private var scope = ""
    private var records: [(Date, String)] = []
    private var bytes = 0
    private var truncated = false
    public init(client: String = "Universal") { self.client = client }
    public func setScope(_ value: String) {
        guard value != scope else { return }
        scope = String(value.prefix(256)); records.removeAll(); bytes = 0; truncated = false
    }
    public func record(_ level: String, _ message: String) {
        guard !scope.isEmpty else { return }
        let now = Date(), safe = ["info", "warning", "error"].contains(level) ? level : "info"
        let line = "\(now.ISO8601Format()) [\(safe)] \(client) - \(DiagnosticRedactor.redact(message))\n"
        records.append((now, line)); bytes += line.utf8.count
        while let first = records.first, now.timeIntervalSince(first.0) > 600 { drop() }
        while records.count > 2048 || bytes > 1_048_576 { drop(); truncated = true }
    }
    private func drop() { bytes -= records.removeFirst().1.utf8.count }
    public func collect() -> JSONValue {
        guard !scope.isEmpty else { return .object([:]) }
        let now = Date(); let text = records.filter { (0...600).contains(now.timeIntervalSince($0.0)) }.map(\.1).joined()
        guard !text.isEmpty else { return .object([:]) }
        return .object(["capturedAt": .string(now.ISO8601Format()), "truncated": .bool(truncated), "logText": .string(text)])
    }
}
