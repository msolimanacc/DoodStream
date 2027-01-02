import Foundation

/// Folder creation, renaming, and listing operations.
public final class FolderService: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    private let transport: any HttpTransport
    private let apiKey: String
    private let maxRetryAfter: TimeInterval

    init(transport: any HttpTransport, apiKey: String, maxRetryAfter: TimeInterval) {
        self.transport = transport
        self.apiKey = apiKey
        self.maxRetryAfter = maxRetryAfter
    }

    /// `GET /folder/create` (mutating — never retried on `5xx`, retried on `429`).
    public func create(name: String, parentId: String? = nil) async throws -> CreatedFolder {
        let cleanName = try Validation.requireNonEmpty(name, field: "name")
        var query: [(String, String)] = [
            ("key", apiKey),
            ("name", cleanName)
        ]
        if let parentId {
            let trimmed = parentId.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                query.append(("parent_id", trimmed))
            }
        }
        let response = try await transport.get(
            path: "/folder/create",
            query: query,
            isIdempotent: false
        )
        return try DoodStreamJSON.parseCreatedFolder(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    /// `GET /folder/rename` (mutating — never retried on `5xx`, retried on `429`).
    public func rename(folderId: String, name: String) async throws -> Bool {
        let cleanId = try Validation.requireNonEmpty(folderId, field: "folderId")
        let cleanName = try Validation.requireNonEmpty(name, field: "name")
        let response = try await transport.get(
            path: "/folder/rename",
            query: [("key", apiKey), ("fld_id", cleanId), ("name", cleanName)],
            isIdempotent: false
        )
        return try DoodStreamJSON.parseBooleanResult(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    /// `GET /folder/list` (idempotent read).
    public func list(folderId: String = "0", onlyFolders: Bool? = nil) async throws -> FolderContents {
        let cleanId = try Validation.requireNonEmpty(folderId, field: "folderId")
        var query: [(String, String)] = [
            ("key", apiKey),
            ("fld_id", cleanId)
        ]
        if let onlyFolders {
            query.append(("only_folders", onlyFolders ? "1" : "0"))
        }
        let response = try await transport.get(
            path: "/folder/list",
            query: query,
            isIdempotent: true
        )
        return try DoodStreamJSON.parseFolderContents(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    public var description: String { "FolderService()" }
    public var debugDescription: String { description }
}
