import Foundation

struct MavelyRegistrationReceipt: Decodable {
    let message: String?
    let gameID: Int?
    let writeToken: String?
    let createdAt: String?

    private enum CodingKeys: String, CodingKey {
        case message
        case gameID = "game_id"
        case writeToken = "write_token"
        case createdAt = "created_at"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        message = try values.decodeIfPresent(String.self, forKey: .message)
        gameID = try? values.decode(Int.self, forKey: .gameID)
        writeToken = try? values.decode(String.self, forKey: .writeToken)
        createdAt = try? values.decode(String.self, forKey: .createdAt)
    }
}

struct RecentRegistrations {
    struct Entry: Codable {
        let gameID: Int
        let writeToken: String
        var createdAt: Date?
        let names: [String]
        let scores: [Int]
        let deposit: Int
    }

    private let key = "mavely.recentRegistrations"
    var defaults: UserDefaults = .standard

    @discardableResult
    func save(
        receipt: MavelyRegistrationReceipt,
        registration: MavelyGameRegistration,
        now: Date = .now
    ) -> Bool {
        guard receipt.message == "OK", let id = receipt.gameID, id > 0,
              let token = receipt.writeToken, !token.isEmpty else { return false }

        do {
            var entries = try read()
            let previous = entries.first { $0.gameID == id }
            let entry = Entry(
                gameID: id,
                writeToken: token,
                createdAt: previous?.createdAt ?? Self.serverDate(receipt.createdAt),
                names: registration.names,
                scores: registration.rates.map { $0 + GameDraft.startingScore },
                deposit: registration.deposit
            )
            entries.removeAll { $0.gameID == id }
            entries.append(entry)
            let retained = unexpired(entries, at: now)
            try write(retained)
            return retained.contains { $0.gameID == id }
        } catch {
            return false
        }
    }

    func reconcile(serverDates: [Int: String] = [:], now: Date = .now) {
        guard defaults.data(forKey: key) != nil else { return }
        do {
            let entries = try read().map { entry in
                var updated = entry
                if updated.createdAt == nil {
                    updated.createdAt = Self.serverDate(serverDates[entry.gameID])
                }
                return updated
            }
            try write(unexpired(entries, at: now))
        } catch {
            // Preserve the existing data if it cannot be decoded or encoded.
        }
    }

    func editableEntries(now: Date = .now) throws -> [Entry] {
        reconcile(now: now)
        return try read()
            .filter { $0.createdAt.map { $0 <= now } ?? false }
            .sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
    }

    func webWriteTokens(now: Date = .now) throws -> [String: String] {
        reconcile(now: now)
        var tokens: [String: String] = [:]
        for entry in try read() where entry.createdAt.map({ $0 <= now }) ?? true {
            tokens["game_write_token:\(entry.gameID)"] = entry.writeToken
        }
        return tokens
    }

    func remove(gameID: Int) {
        guard let entries = try? read() else { return }
        try? write(entries.filter { $0.gameID != gameID })
    }

    private func read() throws -> [Entry] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return try JSONDecoder().decode([Entry].self, from: data)
    }

    private func write(_ entries: [Entry]) throws {
        defaults.set(try JSONEncoder().encode(entries), forKey: key)
    }

    private func unexpired(_ entries: [Entry], at now: Date) -> [Entry] {
        entries.filter { $0.createdAt.map { now.timeIntervalSince($0) < 3600 } ?? true }
    }

    static func serverDate(_ value: String?) -> Date? {
        guard let value else { return nil }
        let normalized = value.replacingOccurrences(of: " ", with: "T")
        let hasZone = normalized.range(of: "[zZ]$|[+-][0-9]{2}:?[0-9]{2}$", options: .regularExpression) != nil
        let text = hasZone ? normalized : normalized + "+09:00"
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }
}
