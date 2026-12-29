struct GameDraft {
    enum Wind: String, CaseIterable {
        case east = "東"
        case south = "南"
        case west = "西"
        case north = "北"
    }

    struct Player {
        var name = ""
        var score: Int?
    }

    // Physical positions in order from the near edge toward the right.
    var players = Array(repeating: Player(), count: Wind.allCases.count)
    var deposit = 0
    private var eastPosition = 0

    var total: Int? {
        let scores = players.compactMap(\.score)
        return scores.count == players.count ? scores.reduce(0, +) : nil
    }

    func wind(at position: Int) -> Wind {
        let winds = Wind.allCases
        return winds[(position - eastPosition + winds.count) % winds.count]
    }

    mutating func setEast(at position: Int) {
        eastPosition = position
    }
}
