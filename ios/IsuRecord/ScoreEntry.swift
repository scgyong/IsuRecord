import Foundation

struct ScoreEntry {
    enum Place: Int, CaseIterable {
        case tenThousands = 100, thousands = 10, hundreds = 1

        var title: String {
            switch self {
            case .tenThousands: "만 자리"
            case .thousands: "천 자리"
            case .hundreds: "백 자리"
            }
        }

        var next: Self {
            switch self {
            case .tenThousands: .thousands
            case .thousands, .hundreds: .hundreds
            }
        }
    }

    static let maximum = 209_900
    private(set) var units = 0
    var negative = false
    var focus = Place.tenThousands

    init(score: Int) { setScore(score) }

    var score: Int { units * (negative ? -100 : 100) }

    mutating func setScore(_ value: Int) {
        let bounded = min(Self.maximum, max(-Self.maximum, value))
        negative = bounded < 0
        units = abs(bounded) / 100
    }

    func digit(_ place: Place) -> Int { digit(place, in: units) }

    func neighboringDigit(_ place: Place, step: Int) -> Int? {
        let next = units + step * place.rawValue
        guard (0...Self.maximum / 100).contains(next) else { return nil }
        return digit(place, in: next)
    }

    private func digit(_ place: Place, in units: Int) -> Int {
        let value = units / place.rawValue
        return place == .tenThousands ? value : value % 10
    }

    func stepRange(for place: Place) -> ClosedRange<Int> {
        let lower = -(units / place.rawValue)
        let upper = (Self.maximum / 100 - units) / place.rawValue
        return lower...upper
    }

    mutating func rotate(_ place: Place, steps: Int) {
        focus = place
        let range = stepRange(for: place)
        units += min(range.upperBound, max(range.lowerBound, steps)) * place.rawValue
    }

    mutating func enter(_ value: Int) -> Bool {
        units += (value - digit(focus)) * focus.rawValue
        if focus == .hundreds { return true }
        focus = focus.next
        return false
    }
}

enum SpokenScore {
    private static let digits: [Character: Int] = [
        "영": 0, "공": 0, "일": 1, "이": 2, "삼": 3, "사": 4,
        "오": 5, "육": 6, "칠": 7, "팔": 8, "구": 9
    ]
    private static let units: [Character: Int] = ["십": 10, "백": 100, "천": 1000]

    static func parse(_ transcript: String) -> Int? {
        parse(transcript, minimumLength: 1)
    }

    static func parsePartial(_ transcript: String) -> Int? {
        parse(transcript, minimumLength: 3)
    }

    private static func parse(_ transcript: String, minimumLength: Int) -> Int? {
        let hasGrouping = transcript.contains(",")
        var text = transcript.filter { !$0.isWhitespace && $0 != "," }
        let hasPointSuffix = text.last == "점"
        if hasPointSuffix { text.removeLast() }

        let negative = text.hasPrefix("마이너스") || text.hasPrefix("-") || text.hasPrefix("−")
        if text.hasPrefix("마이너스") { text.removeFirst(4) }
        else if text.first == "-" || text.first == "+" || text.first == "−" { text.removeFirst() }
        guard (minimumLength...20).contains(text.count) else { return nil }

        let score: Int
        if text.allSatisfy({ digitValue($0) != nil }) {
            let fullValue = decimal(text)
            if hasPointSuffix {
                guard let fullValue else { return nil }
                score = fullValue
            } else if hasGrouping, let fullValue, fullValue >= 1000, fullValue.isMultiple(of: 100) {
                score = fullValue
            } else {
                guard let suffix = decimal(text.suffix(3)) else { return nil }
                score = suffix * 100
            }
        } else {
            let number: Int
            let parts = text.split(separator: "만", omittingEmptySubsequences: false)
            guard parts.count <= 2, let head = smallNumber(parts[0]) else { return nil }
            if parts.count == 1 {
                number = head
            } else {
                guard head <= 20, let tail = smallNumber(parts[1]) else { return nil }
                number = (parts[0].isEmpty ? 1 : head) * 10_000 + tail
            }
            score = !hasPointSuffix && number < 1000 ? number * 100 : number
        }

        guard score <= ScoreEntry.maximum, score.isMultiple(of: 100) else { return nil }
        return negative ? -score : score
    }

    private static func decimal<S: StringProtocol>(_ text: S) -> Int? {
        var value = 0
        for character in text {
            guard let digit = digitValue(character), value <= ScoreEntry.maximum else { return nil }
            value = value * 10 + digit
        }
        return value
    }

    private static func digitValue(_ character: Character) -> Int? {
        guard let value = digits[character] ?? character.wholeNumberValue,
              (0...9).contains(value) else { return nil }
        return value
    }

    private static func smallNumber<S: StringProtocol>(_ text: S) -> Int? {
        if let number = decimal(text) { return number < 10_000 ? number : nil }
        var result = 0
        var digits = ""
        var previousUnit = 10_000
        for character in text {
            guard let unit = units[character] else {
                digits.append(character)
                continue
            }
            guard unit < previousUnit, let coefficient = decimal(digits),
                  digits.isEmpty || (1...9).contains(coefficient) else { return nil }
            result += (digits.isEmpty ? 1 : coefficient) * unit
            previousUnit = unit
            digits = ""
        }
        guard let remainder = decimal(digits), remainder < previousUnit else { return nil }
        return result + remainder
    }
}
