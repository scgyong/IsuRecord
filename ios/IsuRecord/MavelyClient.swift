import Foundation

actor MavelyClient {
    static let shared = MavelyClient()

    struct Member: Decodable, Identifiable {
        let id: Int
        let name: String
    }

    struct RecentGame: Decodable, Identifiable {
        struct Seat {
            let name: String?
            let wind: String?
        }

        let id: Int
        let seats: [Seat]

        private enum CodingKeys: String, CodingKey {
            case id
            case name1 = "name_1", name2 = "name_2", name3 = "name_3", name4 = "name_4"
            case wind1 = "wind_1", wind2 = "wind_2", wind3 = "wind_3", wind4 = "wind_4"
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            id = try fields.decode(Int.self, forKey: .id)
            seats = try zip(
                [CodingKeys.name1, .name2, .name3, .name4],
                [CodingKeys.wind1, .wind2, .wind3, .wind4]
            ).map { name, wind in
                Seat(
                    name: try fields.decodeIfPresent(String.self, forKey: name),
                    wind: try fields.decodeIfPresent(String.self, forKey: wind)
                )
            }
        }
    }

    private struct RecentGamesResponse: Decodable {
        let results: [RecentGame]
    }

    private let session: URLSession
    private let baseURL = URL(string: "https://mavely-da8c3a6d88f9.herokuapp.com")!
    private var membersCache: (items: [Member], expires: Date)?
    private var gamesCache: (items: [RecentGame], expires: Date)?

    init(session: URLSession = .shared) {
        self.session = session
    }

    func fetchMembers() async throws -> [Member] {
        if let membersCache, membersCache.expires > .now {
            return membersCache.items
        }

        let members: [Member] = try await get(
            baseURL.appending(path: "/api/members/", directoryHint: .isDirectory)
        )
        membersCache = (members, .now.addingTimeInterval(30 * 60))
        return members
    }

    func fetchRecentGames() async throws -> [RecentGame] {
        if let gamesCache, gamesCache.expires > .now {
            return gamesCache.items
        }

        let url = baseURL.appending(path: "/api/new_games/", directoryHint: .isDirectory)
            .appending(queryItems: [
                URLQueryItem(name: "ordering", value: "-date"),
                URLQueryItem(name: "page_size", value: "5")
            ])
        let response: RecentGamesResponse = try await get(url)
        gamesCache = (response.results, .now.addingTimeInterval(10 * 60))
        return response.results
    }

    enum RegistrationResult {
        case simulated
        case saved
    }

    func register(_ registration: MavelyGameRegistration) async throws -> RegistrationResult {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let body = try encoder.encode(registration)

        #if MAVELY_LIVE_REGISTRATION
        struct RegistrationResponse: Decodable {
            let message: String?
        }

        let url = baseURL.appending(path: "/api/history/new/", directoryHint: .isDirectory)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              try JSONDecoder().decode(RegistrationResponse.self, from: data).message == "OK" else {
            throw URLError(.badServerResponse)
        }
        return .saved
        #else
        print("[Mavely] 모의 등록 JSON\n" + String(decoding: body, as: UTF8.self))
        return .simulated
        #endif
    }

    private func get<Response: Decodable>(_ url: URL) async throws -> Response {
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(Response.self, from: data)
    }
}
