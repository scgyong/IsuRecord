import Foundation

actor MavelyClient {
    static let shared = MavelyClient()
    static let networkEnabled = true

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
        let date: String?
        let createdAt: String?
        let seats: [Seat]

        private enum CodingKeys: String, CodingKey {
            case id, date
            case createdAt = "created_at"
            case name1 = "name_1", name2 = "name_2", name3 = "name_3", name4 = "name_4"
            case wind1 = "wind_1", wind2 = "wind_2", wind3 = "wind_3", wind4 = "wind_4"
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            id = try fields.decode(Int.self, forKey: .id)
            date = try fields.decodeIfPresent(String.self, forKey: .date)
            createdAt = try fields.decodeIfPresent(String.self, forKey: .createdAt)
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
    private var recentGamesRequest: Task<[RecentGame], Error>?
    private let directoryDefaults = UserDefaults.standard
    private let memberNamesKey = "mavely.cachedMemberNames"
    private let recentNamesKey = "mavely.cachedRecentNames"
    private var latestGameCache: [String: (date: String?, expires: Date)] = [:]

    init(session: URLSession = .shared) {
        self.session = session
    }

    func cachedPlayerDirectory() -> (names: [String], recent: [String]) {
        (
            directoryDefaults.stringArray(forKey: memberNamesKey) ?? [],
            directoryDefaults.stringArray(forKey: recentNamesKey) ?? []
        )
    }

    func fetchMembers() async throws -> [Member] {
        if let membersCache, membersCache.expires > .now {
            print("[Mavely] 작사 목록 캐시 \(membersCache.items.count)건")
            return membersCache.items
        }

        let members: [Member] = try await get(
            baseURL.appending(path: "/api/members/", directoryHint: .isDirectory)
        )
        membersCache = (members, .now.addingTimeInterval(30 * 60))
        print("[Mavely] 작사 목록 조회 완료 \(members.count)건")
        directoryDefaults.set(members.map(\.name), forKey: memberNamesKey)
        return members
    }

    func fetchRecentGames(forceRefresh: Bool = false) async throws -> [RecentGame] {
        if !forceRefresh, let gamesCache, gamesCache.expires > .now {
            print("[Mavely] 최근 대국 캐시 \(gamesCache.items.count)건")
            return gamesCache.items
        }

        if let recentGamesRequest {
            return try await recentGamesRequest.value
        }

        let url = baseURL.appending(path: "/api/new_games/", directoryHint: .isDirectory)
            .appending(queryItems: [
                URLQueryItem(name: "ordering", value: "-date"),
                URLQueryItem(name: "page_size", value: "5")
            ])
        let request = Task {
            let response: RecentGamesResponse = try await get(
                url, cachePolicy: forceRefresh ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy
            )
            reconcileRecentRegistrations(with: response.results)
            gamesCache = (response.results, .now.addingTimeInterval(10 * 60))
            print("[Mavely] 최근 대국 조회 완료 \(response.results.count)건")
            directoryDefaults.set(response.results.flatMap(\.seats).compactMap(\.name), forKey: recentNamesKey)
            return response.results
        }
        recentGamesRequest = request
        defer { recentGamesRequest = nil }
        return try await request.value
    }

    func latestGameDates(for names: [String]) async -> [String: String] {
        let uniqueNames = Set(names)
        guard (2...3).contains(uniqueNames.count) else { return [:] }

        let cached = uniqueNames.filter { (latestGameCache[$0]?.expires ?? .distantPast) > .now }
        var dates = [String: String]()
        for name in cached {
            dates[name] = latestGameCache[name]?.date
        }

        let missing = uniqueNames.subtracting(cached)
        guard missing.count >= 2 else { return dates }

        return await withTaskGroup(of: (String, String?).self) { group in
            for name in missing {
                group.addTask { (name, try? await self.fetchLatestGameDate(for: name)) }
            }
            for await (name, date) in group {
                dates[name] = date
            }
            return dates
        }
    }

    private func fetchLatestGameDate(for name: String) async throws -> String? {
        let url = baseURL.appending(path: "/api/new_games/", directoryHint: .isDirectory)
            .appending(queryItems: [
                URLQueryItem(name: "page", value: "1"),
                URLQueryItem(name: "page_size", value: "1"),
                URLQueryItem(name: "ordering", value: "-date"),
                URLQueryItem(name: "names__contains", value: name)
            ])
        let response: RecentGamesResponse = try await get(url)
        if let game = response.results.first, !game.seats.contains(where: { $0.name == name }) {
            throw URLError(.cannotParseResponse)
        }

        print("[Mavely] 작사별 마지막 대국 조회 완료 \(response.results.count)건")
        let date = response.results.first?.date
        latestGameCache[name] = (date, .now.addingTimeInterval(10 * 60))
        return date
    }

    func reconcileRecentRegistrations(with games: [RecentGame] = []) {
        var dates: [Int: String] = [:]
        for game in games { dates[game.id] = game.createdAt }
        RecentRegistrations().reconcile(serverDates: dates)
    }

    enum RegistrationResult {
        case simulated
        case saved(editableReceiptStored: Bool)
    }

    func register(_ registration: MavelyGameRegistration, live: Bool) async throws -> RegistrationResult {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let body = try encoder.encode(registration)

        guard live else {
            print("[Mavely] 모의 등록 JSON\n" + String(decoding: body, as: UTF8.self))
            return .simulated
        }
        let url = baseURL.appending(path: "/api/history/new/", directoryHint: .isDirectory)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        let (data, response) = try await loggedData(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let receipt = try JSONDecoder().decode(MavelyRegistrationReceipt.self, from: data)
        guard receipt.message == "OK" else { throw URLError(.badServerResponse) }
        let stored = RecentRegistrations().save(receipt: receipt, registration: registration)
        return .saved(editableReceiptStored: stored)
    }

    enum ExtrasCatalog: String {
        case gifts, awards
    }

    private struct ExtraRow: Decodable {
        let id: Int
        let name: String
        let isValid: Bool?

        enum CodingKeys: String, CodingKey {
            case id, name
            case isValid = "is_valid"
        }
    }

    func fetchExtras(_ catalog: ExtrasCatalog, reload: Bool = false) async throws -> [GameDraft.Extra] {
        let cacheKey = "mavely.extras." + catalog.rawValue
        if !reload, let data = directoryDefaults.data(forKey: cacheKey),
           let items = try? JSONDecoder().decode([GameDraft.Extra].self, from: data) {
            print("[Mavely] \(catalog.rawValue) 목록 캐시 \(items.count)건")
            return items
        }
        var query = [URLQueryItem(name: "is_from_comment", value: "true")]
        if catalog == .gifts { query.append(URLQueryItem(name: "is_public", value: "true")) }
        let url = baseURL.appending(path: "/api/\(catalog.rawValue)/", directoryHint: .isDirectory)
            .appending(queryItems: query)
        var request = URLRequest(url: url)
        if reload { request.cachePolicy = .reloadIgnoringLocalCacheData }
        let (data, response) = try await loggedData(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let rows = try JSONDecoder().decode([ExtraRow].self, from: data)
        let items = rows.filter { catalog == .awards || $0.isValid == true }
            .map { GameDraft.Extra(id: $0.id, name: $0.name) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        directoryDefaults.set(try JSONEncoder().encode(items), forKey: cacheKey)
        return items
    }

    private func get<Response: Decodable>(
        _ url: URL, cachePolicy: URLRequest.CachePolicy = .useProtocolCachePolicy
    ) async throws -> Response {
        let (data, response) = try await loggedData(for: URLRequest(url: url, cachePolicy: cachePolicy))
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(Response.self, from: data)
    }

    private func loggedData(for request: URLRequest) async throws -> (Data, URLResponse) {
        guard Self.networkEnabled else { throw URLError(.notConnectedToInternet) }
        let method = request.httpMethod ?? "GET"
        let path = request.url?.path ?? "/"
        let keys = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?
            .queryItems?.map(\.name).joined(separator: ", ") ?? ""
        let operation = keys.isEmpty ? "\(method) \(path)" : "\(method) \(path) (\(keys))"
        print("[Mavely] 요청 \(operation)")
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            print("[Mavely] 응답 \(operation) HTTP \(status), \(data.count) bytes")
            return (data, response)
        } catch {
            print("[Mavely] 요청 실패 \(operation): \(error.localizedDescription)")
            throw error
        }
    }
}
