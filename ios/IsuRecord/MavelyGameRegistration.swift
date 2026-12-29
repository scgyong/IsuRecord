import Foundation

struct MavelyGameRegistration: Encodable {
    enum DraftError: Error, Equatable {
        case invalidSeatCount
        case missingName(GameDraft.Wind)
        case missingScore(GameDraft.Wind)
        case duplicateName(String)
        case scoreOutOfRange(GameDraft.Wind)
    }

    let date: String
    let deposit: Int
    let winds: [String]
    let names: [String]
    let rates: [Int]

    init(draft: GameDraft, playedAt: Date) throws {
        let windOrder = GameDraft.Wind.allCases
        guard draft.players.count == windOrder.count else {
            throw DraftError.invalidSeatCount
        }

        var seenNames = Set<String>()
        var orderedNames: [String] = []
        var orderedRates: [Int] = []

        for wind in windOrder {
            guard let position = draft.players.indices.first(where: { draft.wind(at: $0) == wind }) else {
                throw DraftError.invalidSeatCount
            }
            let player = draft.players[position]
            let name = player.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw DraftError.missingName(wind) }
            guard seenNames.insert(name).inserted else { throw DraftError.duplicateName(name) }
            guard let score = player.score else { throw DraftError.missingScore(wind) }
            let (rate, overflow) = score.subtractingReportingOverflow(25_000)
            guard !overflow else { throw DraftError.scoreOutOfRange(wind) }

            orderedNames.append(name)
            orderedRates.append(rate)
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "Asia/Seoul")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        date = formatter.string(from: playedAt)
        deposit = draft.deposit
        winds = windOrder.map(\.rawValue)
        names = orderedNames
        rates = orderedRates
    }

    private enum CodingKeys: String, CodingKey {
        case gameID = "game_id"
        case date, deposit, winds, names, rates, stars, gifts, yakumans
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encodeNil(forKey: .gameID)
        try fields.encode(date, forKey: .date)
        try fields.encode(deposit, forKey: .deposit)
        try fields.encode(winds, forKey: .winds)
        try fields.encode(names, forKey: .names)
        try fields.encode(rates, forKey: .rates)
        try fields.encode(Array(repeating: 0, count: winds.count), forKey: .stars)
        try fields.encode([String](), forKey: .gifts)
        try fields.encode([String](), forKey: .yakumans)
    }
}
