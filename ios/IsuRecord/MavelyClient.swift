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
            let rate: Int?
            let ranking: Int?
            let stars: Int?
            let uma: Int?
        }

        let id: Int
        let date: String?
        let createdAt: String?
        struct Winner: Decodable {
            let winner: Person
            let gift: GameDraft.Extra?
            let award: Award?
            let status: String?

            struct Award: Decodable {
                let id: Int
                let name: String
                let why: String?

                var isYakuman: Bool {
                    why == "yakuman" || (4...6).contains(id) || (17...29).contains(id)
                }
            }

            struct Person: Decodable { let name: String }
        }

        let seats: [Seat]
        let deposit: Int?
        let gifts: [Winner]
        let awards: [Winner]

        var displayDateTime: String? {
            for timestamp in [date, createdAt].compactMap({ $0 }) {
                if let range = timestamp.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}[ T][0-2][0-9]:[0-5][0-9]"#, options: .regularExpression) {
                    return timestamp[range].replacingOccurrences(of: "T", with: " ")
                }
            }
            return nil
        }

        var displayTime: String? {
            for timestamp in [date, createdAt].compactMap({ $0 }) {
                if let range = timestamp.range(of: #"[ T][0-2][0-9]:[0-5][0-9]"#, options: .regularExpression) {
                    return String(timestamp[range].dropFirst())
                }
            }
            return nil
        }

        func editingDraft(from original: GameDraft) -> GameDraft? {
            guard let deposit else { return nil }
            var draft = original
            draft.startNewGame()
            draft.deposit = deposit
            for position in draft.players.indices {
                let wind = draft.wind(at: position).rawValue
                guard let seat = seats.first(where: { $0.wind == wind }),
                      let name = seat.name, !name.isEmpty, let rate = seat.rate else { return nil }
                let (score, overflow) = rate.addingReportingOverflow(GameDraft.startingScore)
                guard !overflow else { return nil }
                draft.players[position] = .init(
                    name: name, score: score,
                    gifts: gifts.filter { $0.winner.name == name && $0.status != "cancelled" }.compactMap(\.gift),
                    yakumans: awards.filter { $0.winner.name == name && $0.award?.isYakuman == true }.compactMap { $0.award.map { .init(id: $0.id, name: $0.name) } },
                    stars: seat.stars ?? 0
                )
            }
            return draft.duplicateNames.isEmpty ? draft : nil
        }

        private struct Key: CodingKey {
            let stringValue: String
            var intValue: Int? { nil }
            init(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { return nil }
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: Key.self)
            func value<T: Decodable>(_ key: String, as type: T.Type) throws -> T? {
                try fields.decodeIfPresent(type, forKey: Key(stringValue: key))
            }
            id = try fields.decode(Int.self, forKey: Key(stringValue: "id"))
            date = try value("date", as: String.self)
            createdAt = try value("created_at", as: String.self)
            deposit = try value("deposit", as: Int.self)
            gifts = try value("giftwinner_set", as: [Winner].self) ?? []
            awards = try value("awardwinner_set", as: [Winner].self) ?? []
            seats = try (1...4).map { index in
                Seat(name: try value("name_\(index)", as: String.self),
                     wind: try value("wind_\(index)", as: String.self),
                     rate: try value("rate_\(index)", as: Int.self),
                     ranking: try value("ranking_\(index)", as: Int.self),
                     stars: try value("star_\(index)", as: Int.self),
                     uma: try value("uma_\(index)", as: Int.self))
            }
        }
    }

    private struct RecentGamesResponse: Decodable {
        let results: [RecentGame]
        let next: String?
    }

    private let session: URLSession
    private let baseURL = URL(string: "https://mavely-da8c3a6d88f9.herokuapp.com")!
    private var membersCache: (items: [Member], expires: Date)?
    private var gamesCache: (page: RecentGamesResponse, expires: Date)?
    private var recentGamesRequest: Task<RecentGamesResponse, Error>?
    private let directoryDefaults = UserDefaults.standard
    private let memberNamesKey = "mavely.cachedMemberNames"
    private let recentNamesKey = "mavely.cachedRecentNames"
    private let recentDatesKey = "mavely.cachedRecentDates"
    private var latestGameCache: [String: (date: String?, expires: Date)] = [:]

    init(session: URLSession = .shared) {
        self.session = session
    }

    func cachedPlayerDates() -> [String: String] {
        var dates = directoryDefaults.dictionary(forKey: recentDatesKey) as? [String: String] ?? [:]
        for (name, cached) in latestGameCache where dates[name] == nil && cached.expires > .now {
            dates[name] = cached.date
        }
        return dates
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
        try await fetchFirstRecentPage(forceRefresh: forceRefresh).results
    }

    private func fetchFirstRecentPage(forceRefresh: Bool = false) async throws -> RecentGamesResponse {
        if let recentGamesRequest {
            return try await recentGamesRequest.value
        }

        if !forceRefresh, let gamesCache, gamesCache.expires > .now {
            print("[Mavely] 최근 대국 캐시 \(gamesCache.page.results.count)건")
            return gamesCache.page
        }

        let request = Task {
            let response = try await fetchRecentPage(1)
            storeFirstRecentPage(response)
            return response
        }
        recentGamesRequest = request
        defer { recentGamesRequest = nil }
        return try await request.value
    }

    private func storeFirstRecentPage(_ response: RecentGamesResponse) {
        reconcileRecentRegistrations(with: response.results)
        gamesCache = (response, .now.addingTimeInterval(10 * 60))
        print("[Mavely] 공용 최근 대국 캐시 갱신 \(response.results.count)건")
        var dates: [String: String] = [:]
        for game in response.results {
            guard let date = game.displayDateTime else { continue }
            for name in game.seats.compactMap(\.name) where dates[name] == nil {
                dates[name] = date
            }
        }
        directoryDefaults.set(dates, forKey: recentDatesKey)
        directoryDefaults.set(response.results.flatMap(\.seats).compactMap(\.name), forKey: recentNamesKey)
    }

    private func fetchRecentPage(_ number: Int, pageSize: Int = 5) async throws -> RecentGamesResponse {
        let url = baseURL.appending(path: "/api/new_games/", directoryHint: .isDirectory)
            .appending(queryItems: [
                URLQueryItem(name: "page", value: String(number)),
                URLQueryItem(name: "page_size", value: String(pageSize)),
                URLQueryItem(name: "ordering", value: "-date")
            ])
        let response: RecentGamesResponse = try await get(url, cachePolicy: .reloadIgnoringLocalCacheData)
        print("[Mavely] 최근 대국 서버 응답 page=\(number) page_size=\(pageSize) · \(response.results.count)건")
        return response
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
        let date = response.results.first?.displayDateTime
        latestGameCache[name] = (date, .now.addingTimeInterval(10 * 60))
        return date
    }

    func reconcileRecentRegistrations(with games: [RecentGame] = []) {
        var dates: [Int: String] = [:]
        for game in games { dates[game.id] = game.createdAt }
        RecentRegistrations().reconcile(serverDates: dates)
    }

    struct EditingRecord: Identifiable {
        let game: RecentGame
        let canWrite: Bool
        var id: Int { game.id }
    }

    func fetchEditingRecords() async throws -> [EditingRecord] {
        let cutoff = Date.now.addingTimeInterval(-RecentRegistrations.retentionInterval)
        var page = 1
        let pageSize = 100
        var response = try await fetchRecentPage(1, pageSize: pageSize)
        print("[Mavely] 수정 조회 첫 페이지 · 40295 포함=\(response.results.contains { $0.id == 40295 })")
        storeFirstRecentPage(RecentGamesResponse(results: Array(response.results.prefix(5)), next: nil))
        var recent: [RecentGame] = []
        var seen: Set<Int> = []
        while true {
            print("[Mavely] 수정 조회 서버 ID page=\(page) \(response.results.map(\.id))")
            let newGames = response.results.filter { seen.insert($0.id).inserted }
            guard !newGames.isEmpty else { break }
            recent.append(contentsOf: newGames)
            guard response.next != nil, let last = response.results.last else { break }
            if let createdAt = RecentRegistrations.serverDate(last.createdAt), createdAt <= cutoff { break }
            page += 1
            response = try await fetchRecentPage(page, pageSize: pageSize)
        }
        reconcileRecentRegistrations(with: recent)
        let ids = Set(try RecentRegistrations().editableEntries().map(\.gameID))
        var records = recent.filter { ids.contains($0.id) }
        #if DEBUG
        let preferredIDs = [40295, 40360, 40341]
        let examples = preferredIDs.compactMap { id in recent.first { $0.id == id } }
        let exampleIDs = Set(examples.map(\.id))
        let fallback = recent.lazy.filter { !exampleIDs.contains($0.id) }.prefix(preferredIDs.count - examples.count)
        let previewIDs = exampleIDs.union(fallback.map(\.id))
        records = recent.filter { ids.contains($0.id) || previewIDs.contains($0.id) }
        #endif
        print("[Mavely] 수정 목록 ID \(records.map(\.id))")
        return records.map { EditingRecord(game: $0, canWrite: ids.contains($0.id)) }
    }

    func fetchEditingDetail(for record: EditingRecord) async throws -> EditingRecord {
        let game: RecentGame = try await get(gameURL(record.id), cachePolicy: .reloadIgnoringLocalCacheData)
        guard game.id == record.id else { throw URLError(.badServerResponse) }
        return EditingRecord(game: game, canWrite: record.canWrite)
    }

    private func gameURL(_ id: Int) -> URL {
        baseURL.appending(path: "/api/new_games/\(id)/", directoryHint: .isDirectory)
    }

    private func writeRequest(id: Int, url: URL, method: String) throws -> URLRequest {
        guard let receipt = try RecentRegistrations().editableEntries().first(where: { $0.gameID == id }),
              !receipt.writeToken.isEmpty else { throw URLError(.userAuthenticationRequired) }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(receipt.writeToken, forHTTPHeaderField: "X-Game-Write-Token")
        return request
    }

    func update(_ registration: MavelyGameRegistration, id: Int) async throws {
        let url = baseURL.appending(path: "/api/history/new/", directoryHint: .isDirectory)
        var request = try writeRequest(id: id, url: url, method: "PUT")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(registration)
        let (_, response) = try await loggedData(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode)
        else { throw URLError(.badServerResponse) }
        gamesCache = nil
    }

    func deleteGame(id: Int) async throws {
        let request = try writeRequest(id: id, url: gameURL(id), method: "DELETE")
        let (_, response) = try await loggedData(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode)
        else { throw URLError(.badServerResponse) }
        gamesCache = nil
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
        gamesCache = nil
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
            let delegate = request.value(forHTTPHeaderField: "X-Game-Write-Token") == nil
                ? nil : RejectWriteRedirects()
            let (data, response) = try await session.data(for: request, delegate: delegate)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            print("[Mavely] 응답 \(operation) HTTP \(status), \(data.count) bytes")
            return (data, response)
        } catch {
            print("[Mavely] 요청 실패 \(operation): \(error.localizedDescription)")
            throw error
        }
    }
}


private final class RejectWriteRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
