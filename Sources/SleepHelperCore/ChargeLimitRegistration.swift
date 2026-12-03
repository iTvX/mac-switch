import Foundation

/// The battery level limits powerd is enforcing, as printed by `pmset -g battlimit`.
/// This is the system's answer; a saved preference only records what was asked for.
public struct ChargeLimitRegistration: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        public var limit: Int
        public var reason: String
        public var terminated: Bool

        public init(limit: Int, reason: String, terminated: Bool) {
            self.limit = limit
            self.reason = reason
            self.terminated = terminated
        }
    }

    public static let manualReason = "manualChargeLimit"
    public static let optimizedChargingReason = "optimizedBatteryCharging"
    public static let none = ChargeLimitRegistration(entries: [])

    public var entries: [Entry]

    public init(entries: [Entry]) { self.entries = entries }

    /// Targets of the user's charge limit that powerd currently enforces.
    public var manualLimits: [Int] {
        entries.filter { $0.reason == Self.manualReason && !$0.terminated }.map(\.limit)
    }

    /// The enforced charge limit, when every active manual entry agrees on it.
    public var confirmedManualLimit: Int? {
        let limits = Set(manualLimits)
        return limits.count == 1 ? limits.first : nil
    }

    /// A manual entry exists, even one powerd has stopped enforcing.
    public var hasManualEntry: Bool {
        entries.contains { $0.reason == Self.manualReason }
    }

    /// The level Optimized Battery Charging is holding at, while it is holding.
    public var optimizedChargingLimit: Int? {
        entries.first { $0.reason == Self.optimizedChargingReason && !$0.terminated }?.limit
    }

    /// Returns nil for output this parser does not recognize, so an unfamiliar
    /// format is never mistaken for "no limit".
    public static func parse(_ output: String) -> ChargeLimitRegistration? {
        guard output.utf8.count <= 64 * 1024 else { return nil }
        let text = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if text == "No battery level limits set" { return ChargeLimitRegistration.none }
        let header = "Battery level limits:"
        guard text.hasPrefix(header) else { return nil }
        let body = text.dropFirst(header.count).trimmingCharacters(in: .whitespacesAndNewlines)
        guard body.hasPrefix("("), body.hasSuffix(")") else { return nil }
        let list = body.dropFirst().dropLast().trimmingCharacters(in: .whitespacesAndNewlines)
        if list.isEmpty { return ChargeLimitRegistration.none }

        var entries: [Entry] = []
        var rest = Substring(list)
        while !rest.isEmpty {
            guard rest.hasPrefix("{"), let close = rest.firstIndex(of: "}") else { return nil }
            let row = rest[rest.index(after: rest.startIndex)..<close]
            guard !row.contains("{"), let entry = parseRow(row) else { return nil }
            entries.append(entry)
            rest = rest[rest.index(after: close)...].drop(while: \.isWhitespace)
            if rest.hasPrefix(",") {
                rest = rest.dropFirst().drop(while: \.isWhitespace)
                guard !rest.isEmpty else { return nil }
            } else if !rest.isEmpty {
                return nil
            }
        }
        return ChargeLimitRegistration(entries: entries)
    }

    private static func parseRow(_ row: Substring) -> Entry? {
        var values: [String: String] = [:]
        for field in row.split(separator: ";") {
            let trimmed = field.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            guard let separator = trimmed.firstIndex(of: "=") else { return nil }
            let key = trimmed[..<separator].trimmingCharacters(in: .whitespaces)
            var value = trimmed[trimmed.index(after: separator)...].trimmingCharacters(in: .whitespaces)
            if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
                value = String(value.dropFirst().dropLast())
            }
            guard !key.isEmpty, !value.isEmpty, values[key] == nil else { return nil }
            values[key] = value
        }
        guard let limitText = values["chargeSocLimitSoc"], let limit = Int(limitText), (1...100).contains(limit),
              let reason = values["chargeSocLimitReason"] else { return nil }
        let terminated: Bool
        switch values["Terminated"] {
        case nil, "0": terminated = false
        case "1": terminated = true
        default: return nil
        }
        return Entry(limit: limit, reason: reason, terminated: terminated)
    }
}
