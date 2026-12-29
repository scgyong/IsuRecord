import Foundation

enum PlayerNameSearch {
    static func matches(_ name: String, query: String) -> Bool {
        let letters = Array(name.precomposedStringWithCanonicalMapping.lowercased().unicodeScalars)
        let search = Array(query.trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCanonicalMapping.lowercased().unicodeScalars)
        guard !search.isEmpty else { return true }
        guard search.count <= letters.count else { return false }

        return (0...(letters.count - search.count)).contains { start in
            zip(letters[start...], search).allSatisfy { letter, term in
                if letter == term { return true }
                guard !(0xAC00...0xD7A3).contains(term.value), let initial = consonantIndex(term) else {
                    return false
                }
                return consonantIndex(letter) == initial
            }
        }
    }

    private static func consonantIndex(_ scalar: Unicode.Scalar) -> Int? {
        let keys = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ".unicodeScalars)
        switch scalar.value {
        case 0xAC00...0xD7A3:
            return Int(scalar.value - 0xAC00) / 588
        case 0x1100...0x1112:
            return Int(scalar.value - 0x1100)
        default:
            return keys.firstIndex(of: scalar)
        }
    }

    static func speechScore(for name: String, transcript: String) -> Int {
        let spoken = transcript.lowercased().filter(\.isLetter)
        let candidate = name.lowercased().filter(\.isLetter)
        let base = spoken.unicodeScalars.contains(where: { (97...122).contains($0.value) })
            ? candidate : candidate.replacingOccurrences(of: "[a-z]+$", with: "", options: .regularExpression)
        let source = Array(spoken.decomposedStringWithCanonicalMapping.unicodeScalars)
        let target = Array(base.decomposedStringWithCanonicalMapping.unicodeScalars)
        let length = max(source.count, target.count)
        guard !source.isEmpty, !target.isEmpty else { return 0 }

        var row = Array(0...target.count)
        for (index, letter) in source.enumerated() {
            var diagonal = row[0]
            row[0] = index + 1
            for (column, other) in target.enumerated() {
                let next = column + 1
                let previous = row[next]
                row[next] = min(row[column] + 1, previous + 1, diagonal + (letter == other ? 0 : 1))
                diagonal = previous
            }
        }
        return 100 * (length - row[target.count]) / length
    }
}
