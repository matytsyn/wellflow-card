import Foundation

struct WellflowAPI {
    static let endpoint = URL(string: "https://api.wellflow.dev/v1/")!

    enum Failure: LocalizedError {
        case unauthorized
        case http(Int)
        case invalidResponse
        case repeatedCursor

        var errorDescription: String? {
            switch self {
            case .unauthorized: "Wellflow отклонил API-ключ. Проверьте его в настройках."
            case .http(429): "Wellflow ограничил частоту запросов. Попробуйте позже."
            case .http(let code): "Wellflow вернул ошибку (HTTP \(code))."
            case .invalidResponse, .repeatedCursor: "Wellflow вернул некорректный ответ."
            }
        }
    }

    private struct Balance: Decodable {
        let balanceCents: Decimal
    }

    private struct UsagePage: Decodable {
        struct Event: Decodable {
            let createdAt: Date
            let costCents: Decimal
        }

        let data: [Event]
        let nextCursor: String?
    }

    private final class RejectRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let network: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration, delegate: RejectRedirects(), delegateQueue: nil)
    }()

    let apiKey: String
    var send: (URLRequest) async throws -> (Data, URLResponse) = { request in
        try await network.data(for: request)
    }

    func balance() async throws -> Decimal {
        let result: Balance = try await get("balance")
        return result.balanceCents / 100
    }

    func spending(from start: Date, through end: Date) async throws -> Decimal {
        var limit = 100
        var cursor: String?
        var seenCursors = Set<String>()
        var total: Decimal = 0

        while true {
            try Task.checkCancellation()
            var query = [URLQueryItem(name: "limit", value: String(limit))]
            if let cursor {
                query.append(URLQueryItem(name: "cursor", value: cursor))
            }

            let page: UsagePage
            do {
                page = try await get("usage", query: query)
            } catch Failure.http(let status) where cursor == nil && limit == 100 && [400, 422].contains(status) {
                limit = 20
                continue
            }

            // Wellflow orders history newest first, so reaching yesterday finishes the query.
            for event in page.data {
                if event.createdAt < start { return total / 100 }
                if event.createdAt <= end { total += event.costCents }
            }
            guard let next = page.nextCursor else { return total / 100 }
            guard !next.isEmpty, seenCursors.insert(next).inserted else {
                throw Failure.repeatedCursor
            }
            cursor = next
        }
    }

    private func get<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        let url = Self.endpoint.appendingPathComponent(path)
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        components.queryItems = query.isEmpty ? nil : query
        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await send(request)
        guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
        switch http.statusCode {
        case 200: break
        case 401, 403: throw Failure.unauthorized
        default: throw Failure.http(http.statusCode)
        }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer().decode(String.self)
            let parser = ISO8601DateFormatter()
            parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = parser.date(from: value) { return date }
            parser.formatOptions = [.withInternetDateTime]
            guard let date = parser.date(from: value) else { throw Failure.invalidResponse }
            return date
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw Failure.invalidResponse
        }
    }
}
