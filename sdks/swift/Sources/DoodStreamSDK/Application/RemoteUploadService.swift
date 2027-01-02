import Foundation

/// Remote URL upload queuing, listing, status, slot usage, and queue actions.
public final class RemoteUploadService: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    private let transport: any HttpTransport
    private let apiKey: String
    private let maxRetryAfter: TimeInterval

    init(transport: any HttpTransport, apiKey: String, maxRetryAfter: TimeInterval) {
        self.transport = transport
        self.apiKey = apiKey
        self.maxRetryAfter = maxRetryAfter
    }

    /// `GET /upload/url` (mutating — never retried on `5xx`, retried on `429`).
    public func add(
        url: String,
        folderId: String? = nil,
        newTitle: String? = nil
    ) async throws -> RemoteUploadAdded {
        let cleanURL = try Validation.validateHttpUrl(url, field: "url")
        var query: [(String, String)] = [
            ("key", apiKey),
            ("url", cleanURL)
        ]
        if let folderId {
            let trimmed = folderId.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                query.append(("fld_id", trimmed))
            }
        }
        if let newTitle {
            let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                query.append(("new_title", trimmed))
            }
        }
        let response = try await transport.get(
            path: "/upload/url",
            query: query,
            isIdempotent: false
        )
        return try DoodStreamJSON.parseRemoteUploadAdded(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    /// `GET /urlupload/list` (idempotent read).
    public func list() async throws -> [RemoteUploadItem] {
        let response = try await transport.get(
            path: "/urlupload/list",
            query: [("key", apiKey)],
            isIdempotent: true
        )
        return try DoodStreamJSON.parseRemoteUploadList(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    /// `GET /urlupload/status` (idempotent read).
    public func getStatus(fileCode: String) async throws -> [RemoteUploadItem] {
        let cleanCode = try Validation.requireNonEmpty(fileCode, field: "fileCode")
        let response = try await transport.get(
            path: "/urlupload/status",
            query: [("key", apiKey), ("file_code", cleanCode)],
            isIdempotent: true
        )
        return try DoodStreamJSON.parseRemoteUploadList(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    /// `GET /urlupload/slots` (idempotent read).
    public func getSlots() async throws -> RemoteUploadSlots {
        let response = try await transport.get(
            path: "/urlupload/slots",
            query: [("key", apiKey)],
            isIdempotent: true
        )
        return try DoodStreamJSON.parseRemoteUploadSlots(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    /// `GET /urlupload/actions` (mutating — never retried on `5xx`, retried on `429`).
    public func performActions(
        restartErrors: Bool = false,
        clearErrors: Bool = false,
        clearAll: Bool = false,
        deleteCode: String? = nil
    ) async throws -> RemoteUploadActionResult {
        let cleanDelete: String?
        if let deleteCode {
            let trimmed = deleteCode.trimmingCharacters(in: .whitespacesAndNewlines)
            cleanDelete = trimmed.isEmpty ? nil : trimmed
        } else {
            cleanDelete = nil
        }

        guard restartErrors || clearErrors || clearAll || cleanDelete != nil else {
            throw DoodStreamError.makeValidation(
                field: "actions",
                message: "At least one remote upload action (restartErrors, clearErrors, clearAll, or deleteCode) is required."
            )
        }

        var query: [(String, String)] = [("key", apiKey)]
        if restartErrors { query.append(("restart_errors", "1")) }
        if clearErrors { query.append(("clear_errors", "1")) }
        if clearAll { query.append(("clear_all", "1")) }
        if let cleanDelete { query.append(("delete_code", cleanDelete)) }

        let response = try await transport.get(
            path: "/urlupload/actions",
            query: query,
            isIdempotent: false
        )
        return try DoodStreamJSON.parseRemoteUploadActionResult(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    public func restartErrors() async throws -> RemoteUploadActionResult {
        try await performActions(restartErrors: true)
    }

    public func clearErrors() async throws -> RemoteUploadActionResult {
        try await performActions(clearErrors: true)
    }

    public func clearAll() async throws -> RemoteUploadActionResult {
        try await performActions(clearAll: true)
    }

    public func deleteTransfer(fileCode: String) async throws -> RemoteUploadActionResult {
        let cleanCode = try Validation.requireNonEmpty(fileCode, field: "fileCode")
        return try await performActions(deleteCode: cleanCode)
    }

    public var description: String { "RemoteUploadService()" }
    public var debugDescription: String { description }
}
