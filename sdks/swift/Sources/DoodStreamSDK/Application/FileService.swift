import Foundation

/// File listing, status checks, metadata, images, renaming, moving, and video search operations.
public final class FileService: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    private let transport: any HttpTransport
    private let apiKey: String
    private let maxRetryAfter: TimeInterval

    init(transport: any HttpTransport, apiKey: String, maxRetryAfter: TimeInterval) {
        self.transport = transport
        self.apiKey = apiKey
        self.maxRetryAfter = maxRetryAfter
    }

    /// `GET /file/list` (idempotent read).
    public func list(
        page: Int? = nil,
        perPage: Int? = nil,
        folderId: String? = nil,
        created: String? = nil
    ) async throws -> FileListPage {
        var query: [(String, String)] = [("key", apiKey)]
        if let validPage = try Validation.requirePositive(page, field: "page") {
            query.append(("page", String(validPage)))
        }
        if let validPerPage = try Validation.requireRange(perPage, min: 1, max: 200, field: "perPage") {
            query.append(("per_page", String(validPerPage)))
        }
        if let folderId {
            let trimmed = folderId.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                query.append(("fld_id", trimmed))
            }
        }
        if let validCreated = try Validation.validateCreatedFilter(created, field: "created") {
            query.append(("created", validCreated))
        }
        let response = try await transport.get(
            path: "/file/list",
            query: query,
            isIdempotent: true
        )
        return try DoodStreamJSON.parseFileListPage(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    /// Convenience overload accepting a non-negative integer number of minutes ago.
    public func list(
        page: Int? = nil,
        perPage: Int? = nil,
        folderId: String? = nil,
        createdMinutesAgo: Int
    ) async throws -> FileListPage {
        guard createdMinutesAgo >= 0 else {
            throw DoodStreamError.makeValidation(
                field: "created",
                message: "created must be a non-negative integer (minutes ago)."
            )
        }
        return try await list(
            page: page,
            perPage: perPage,
            folderId: folderId,
            created: String(createdMinutesAgo)
        )
    }

    /// `GET /file/check` (idempotent read, single file code).
    public func checkStatus(fileCode: String) async throws -> [FileStatusItem] {
        try await checkStatus(fileCodes: [fileCode])
    }

    /// `GET /file/check` (idempotent read, batch joined with `,`).
    public func checkStatus(fileCodes: [String]) async throws -> [FileStatusItem] {
        let joined = try Validation.requireNonEmptyList(fileCodes, field: "fileCode")
        let response = try await transport.get(
            path: "/file/check",
            query: [("key", apiKey), ("file_code", joined)],
            isIdempotent: true
        )
        return try DoodStreamJSON.parseFileStatusList(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    /// `GET /file/info` (idempotent read, single file code).
    public func getInfo(fileCode: String) async throws -> [FileInfoItem] {
        try await getInfo(fileCodes: [fileCode])
    }

    /// `GET /file/info` (idempotent read, batch joined with `,`).
    public func getInfo(fileCodes: [String]) async throws -> [FileInfoItem] {
        let joined = try Validation.requireNonEmptyList(fileCodes, field: "fileCode")
        let response = try await transport.get(
            path: "/file/info",
            query: [("key", apiKey), ("file_code", joined)],
            isIdempotent: true
        )
        return try DoodStreamJSON.parseFileInfoList(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    /// `GET /file/image` (idempotent read, single file code).
    public func getImages(fileCode: String) async throws -> [FileImageItem] {
        try await getImages(fileCodes: [fileCode])
    }

    /// `GET /file/image` (idempotent read, batch joined with `,`).
    public func getImages(fileCodes: [String]) async throws -> [FileImageItem] {
        let joined = try Validation.requireNonEmptyList(fileCodes, field: "fileCode")
        let response = try await transport.get(
            path: "/file/image",
            query: [("key", apiKey), ("file_code", joined)],
            isIdempotent: true
        )
        return try DoodStreamJSON.parseFileImageList(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    /// `GET /file/rename` (mutating — never retried on `5xx`, retried on `429`).
    public func rename(fileCode: String, title: String) async throws -> Bool {
        let cleanCode = try Validation.requireNonEmpty(fileCode, field: "fileCode")
        let cleanTitle = try Validation.requireNonEmpty(title, field: "title")
        let response = try await transport.get(
            path: "/file/rename",
            query: [("key", apiKey), ("file_code", cleanCode), ("title", cleanTitle)],
            isIdempotent: false
        )
        return try DoodStreamJSON.parseBooleanResult(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    /// `GET /file/move` (mutating — never retried on `5xx`, retried on `429`).
    public func move(fileCode: String, folderId: String = "0") async throws -> Bool {
        let cleanCode = try Validation.requireNonEmpty(fileCode, field: "fileCode")
        let cleanFolder = try Validation.requireNonEmpty(folderId, field: "folderId")
        let response = try await transport.get(
            path: "/file/move",
            query: [("key", apiKey), ("file_code", cleanCode), ("fld_id", cleanFolder)],
            isIdempotent: false
        )
        return try DoodStreamJSON.parseBooleanResult(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    /// `GET /search/videos` (idempotent read).
    public func searchVideos(searchTerm: String) async throws -> [FileListItem] {
        let cleanTerm = try Validation.requireNonEmpty(searchTerm, field: "searchTerm")
        let response = try await transport.get(
            path: "/search/videos",
            query: [("key", apiKey), ("search_term", cleanTerm)],
            isIdempotent: true
        )
        return try DoodStreamJSON.parseSearchVideos(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    public var description: String { "FileService()" }
    public var debugDescription: String { description }
}
