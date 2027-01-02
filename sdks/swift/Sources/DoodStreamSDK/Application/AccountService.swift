import Foundation

/// Account metadata, stats, and DMCA report operations.
public final class AccountService: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    private let transport: any HttpTransport
    private let apiKey: String
    private let maxRetryAfter: TimeInterval

    init(transport: any HttpTransport, apiKey: String, maxRetryAfter: TimeInterval) {
        self.transport = transport
        self.apiKey = apiKey
        self.maxRetryAfter = maxRetryAfter
    }

    /// `GET /account/info` (idempotent read)
    public func getInfo() async throws -> AccountInfo {
        let response = try await transport.get(
            path: "/account/info",
            query: [("key", apiKey)],
            isIdempotent: true
        )
        return try DoodStreamJSON.parseAccountInfo(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    /// `GET /account/stats` (idempotent read)
    public func getStats(
        last: Int? = nil,
        fromDate: String? = nil,
        toDate: String? = nil
    ) async throws -> [AccountStat] {
        var query: [(String, String)] = [("key", apiKey)]
        if let validLast = try Validation.requirePositive(last, field: "last") {
            query.append(("last", String(validLast)))
        }
        if let validFrom = try Validation.validateDateOnly(fromDate, field: "fromDate") {
            query.append(("from_date", validFrom))
        }
        if let validTo = try Validation.validateDateOnly(toDate, field: "toDate") {
            query.append(("to_date", validTo))
        }
        let response = try await transport.get(
            path: "/account/stats",
            query: query,
            isIdempotent: true
        )
        return try DoodStreamJSON.parseAccountStats(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    /// `GET /dmca/list` (idempotent read)
    public func getDmcaList(
        perPage: Int? = nil,
        page: Int? = nil
    ) async throws -> [DmcaItem] {
        var query: [(String, String)] = [("key", apiKey)]
        if let validPerPage = try Validation.requireRange(perPage, min: 1, max: 200, field: "perPage") {
            query.append(("per_page", String(validPerPage)))
        }
        if let validPage = try Validation.requirePositive(page, field: "page") {
            query.append(("page", String(validPage)))
        }
        let response = try await transport.get(
            path: "/dmca/list",
            query: query,
            isIdempotent: true
        )
        return try DoodStreamJSON.parseDmcaList(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    public var description: String { "AccountService()" }
    public var debugDescription: String { description }
}
