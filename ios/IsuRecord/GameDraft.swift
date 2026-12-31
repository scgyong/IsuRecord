import Foundation

struct GameDraft: Equatable {
    static let startingScore = 25_000
    static let requiredTotal = 100_000

    enum Wind: String, CaseIterable {
        case east = "東"
        case south = "南"
        case west = "西"
        case north = "北"

        var seatName: String {
            switch self {
            case .east: return "동가"
            case .south: return "남가"
            case .west: return "서가"
            case .north: return "북가"
            }
        }
    }

    struct Extra: Codable, Identifiable, Hashable {
        let id: Int
        let name: String
    }

    struct Player: Equatable {
        var name = ""
        var score: Int? = GameDraft.startingScore
        var gifts: [Extra] = []
        var yakumans: [Extra] = []
        var stars = 0

        var extrasLabel: String {
            gifts.isEmpty && yakumans.isEmpty ? "역만 / 후원" : "역만 \(yakumans.count) / 후원 \(gifts.count)"
        }
    }

    // Physical positions in order from the near edge toward the right.
    var players = Array(repeating: Player(), count: Wind.allCases.count)
    var deposit = 0
    private var eastPosition = 0

    var duplicateNames: Set<String> {
        var seen: Set<String> = []
        var duplicates: Set<String> = []
        for player in players {
            let name = player.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty && !seen.insert(name).inserted { duplicates.insert(name) }
        }
        return duplicates
    }

    var hasOnlyStartingScores: Bool {
        players.allSatisfy { $0.score == Self.startingScore }
    }

    mutating func startNewGame() {
        players = Array(repeating: Player(), count: Wind.allCases.count)
        deposit = 0
    }

    mutating func startNewGame(with namesByWind: [Wind: String]) -> Bool {
        guard namesByWind.count == Wind.allCases.count,
              namesByWind.values.allSatisfy({ !$0.isEmpty }),
              Set(namesByWind.values).count == Wind.allCases.count else { return false }

        startNewGame()
        for seat in players.indices {
            players[seat].name = namesByWind[wind(at: seat)] ?? ""
        }
        return true
    }

    var total: Int? {
        let scores = players.compactMap(\.score)
        return scores.count == players.count ? scores.reduce(deposit, +) : nil
    }

    func remainingScore(for position: Int) -> Int? {
        let otherScores = players.indices.filter { $0 != position }.compactMap { players[$0].score }
        guard otherScores.count == players.count - 1 else { return nil }

        let remaining = Self.requiredTotal - otherScores.reduce(deposit, +)
        return (-999_900...999_900).contains(remaining) ? remaining : nil
    }

    func wind(at position: Int) -> Wind {
        let winds = Wind.allCases
        return winds[(position - eastPosition + winds.count) % winds.count]
    }

    mutating func swapPlayerNames(at first: Int, and second: Int) {
        let firstScore = players[first].score
        let secondScore = players[second].score
        players.swapAt(first, second)
        players[first].score = firstScore
        players[second].score = secondScore
    }

    mutating func setEast(at position: Int) {
        eastPosition = position
    }
}
