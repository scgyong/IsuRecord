import Foundation

struct MavelyGameRegistration: Encodable {
    enum DraftError: Error, Equatable {
        case invalidSeatCount
        case missingName(GameDraft.Wind)
        case missingScore(GameDraft.Wind)
        case duplicateName(String)
        case scoreOutOfRange(GameDraft.Wind)
    }

    let gameID: Int?
    let date: String
    let deposit: Int
    let winds: [String]
    let names: [String]
    let rates: [Int]
    private let stars: [Int]
    private struct Gift: Encodable { let name: String; let giftId: Int }
    private struct Yakuman: Encodable { let name: String; let yakumanId: Int }
    private let gifts: [Gift]
    private let yakumans: [Yakuman]

    init(draft: GameDraft, playedAt: Date, gameID: Int? = nil) throws {
        let windOrder = GameDraft.Wind.allCases
        guard draft.players.count == windOrder.count else {
            throw DraftError.invalidSeatCount
        }

        var seenNames = Set<String>()
        var orderedNames: [String] = []
        var orderedRates: [Int] = []
        var orderedStars: [Int] = []
        var orderedGifts: [Gift] = []
        var orderedYakumans: [Yakuman] = []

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
            orderedStars.append(player.stars)
            orderedGifts += player.gifts.map { Gift(name: name, giftId: $0.id) }
            orderedYakumans += player.yakumans.map { Yakuman(name: name, yakumanId: $0.id) }
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "Asia/Seoul")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        self.gameID = gameID
        date = formatter.string(from: playedAt)
        deposit = draft.deposit
        winds = windOrder.map(\.rawValue)
        names = orderedNames
        rates = orderedRates
        stars = orderedStars
        gifts = orderedGifts
        yakumans = orderedYakumans
    }

    private enum CodingKeys: String, CodingKey {
        case gameID = "game_id"
        case date, deposit, winds, names, rates, stars, gifts, yakumans
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        if let gameID {
            try fields.encode(gameID, forKey: .gameID)
        } else {
            try fields.encodeNil(forKey: .gameID)
            try fields.encode(date, forKey: .date)
        }
        try fields.encode(deposit, forKey: .deposit)
        try fields.encode(winds, forKey: .winds)
        try fields.encode(names, forKey: .names)
        try fields.encode(rates, forKey: .rates)
        try fields.encode(stars, forKey: .stars)
        try fields.encode(gifts, forKey: .gifts)
        try fields.encode(yakumans, forKey: .yakumans)
    }
}
