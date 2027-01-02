import Foundation

/// Upload server discovery, streaming multipart file upload, and file cloning operations.
public final class UploadService: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    private let transport: any HttpTransport
    private let apiKey: String
    private let maxRetryAfter: TimeInterval

    init(transport: any HttpTransport, apiKey: String, maxRetryAfter: TimeInterval) {
        self.transport = transport
        self.apiKey = apiKey
        self.maxRetryAfter = maxRetryAfter
    }

    /// `GET /upload/server` (idempotent read)
    public func getUploadServer() async throws -> UploadServer {
        let response = try await transport.get(
            path: "/upload/server",
            query: [("key", apiKey)],
            isIdempotent: true
        )
        return try DoodStreamJSON.parseUploadServer(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    /// `POST {uploadServerUrl}?{encodedApiKey}` from a local file URL (replayable on `429`).
    public func uploadLocalFile(
        uploadServerUrl: String,
        fileURL: URL,
        folderId: String? = nil,
        fileName: String? = nil,
        contentType: String = "application/octet-stream"
    ) async throws -> UploadedFile {
        let uploadURL = try buildUploadURL(serverUrl: uploadServerUrl)
        let fields = makeUploadFields(folderId: folderId)
        let capturedKey = apiKey
        let response = try await transport.postMultipart(
            uploadURL: uploadURL,
            isReplayable: true
        ) {
            try MultipartFileBuilder.buildFromFileURL(
                fileURL,
                fields: fields,
                fileName: fileName,
                contentType: contentType,
                apiKey: capturedKey
            )
        }
        return try DoodStreamJSON.parseUploadedFile(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    /// `POST {uploadServerUrl}?{encodedApiKey}` from a non-replayable `InputStream`
    /// (assembled to temp file synchronously before any `await`; never retried on `429` or `5xx`).
    public func uploadLocalFile(
        uploadServerUrl: String,
        stream: sending InputStream,
        fileName: String,
        contentType: String = "application/octet-stream",
        folderId: String? = nil
    ) async throws -> UploadedFile {
        let cleanFileName = try Validation.requireNonEmpty(fileName, field: "fileName")
        let uploadURL = try buildUploadURL(serverUrl: uploadServerUrl)
        let fields = makeUploadFields(folderId: folderId)
        let tempFile = try MultipartFileBuilder.buildFromStream(
            stream,
            fields: fields,
            fileName: cleanFileName,
            contentType: contentType,
            apiKey: apiKey
        )
        defer { tempFile.cleanup() }
        let response = try await transport.postMultipart(
            uploadURL: uploadURL,
            isReplayable: false,
            bodyFactory: { tempFile }
        )
        return try DoodStreamJSON.parseUploadedFile(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    /// `POST {uploadServerUrl}?{encodedApiKey}` from a replayable `InputStream` factory
    /// (reuses `uploadServerUrl` and invokes `streamFactory` per attempt on `429` retry).
    public func uploadLocalFile(
        uploadServerUrl: String,
        fileName: String,
        contentType: String = "application/octet-stream",
        folderId: String? = nil,
        streamFactory: @escaping @Sendable () throws -> InputStream
    ) async throws -> UploadedFile {
        let cleanFileName = try Validation.requireNonEmpty(fileName, field: "fileName")
        let uploadURL = try buildUploadURL(serverUrl: uploadServerUrl)
        let fields = makeUploadFields(folderId: folderId)
        let capturedKey = apiKey
        let response = try await transport.postMultipart(
            uploadURL: uploadURL,
            isReplayable: true
        ) {
            let stream = try streamFactory()
            return try MultipartFileBuilder.buildFromStream(
                stream,
                fields: fields,
                fileName: cleanFileName,
                contentType: contentType,
                apiKey: capturedKey
            )
        }
        return try DoodStreamJSON.parseUploadedFile(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    /// Chains `GET /upload/server` + replayable streaming upload from a local file URL.
    public func uploadFile(
        at fileURL: URL,
        folderId: String? = nil,
        fileName: String? = nil,
        contentType: String = "application/octet-stream"
    ) async throws -> UploadedFile {
        let server = try await getUploadServer()
        return try await uploadLocalFile(
            uploadServerUrl: server.url,
            fileURL: fileURL,
            folderId: folderId,
            fileName: fileName,
            contentType: contentType
        )
    }

    /// Chains `GET /upload/server` + non-replayable streaming upload from an `InputStream`.
    ///
    /// The stream is drained into a temporary file before any `await`, so it never crosses
    /// an async isolation boundary and is never buffered in RAM.
    public func uploadFile(
        stream: sending InputStream,
        fileName: String,
        contentType: String = "application/octet-stream",
        folderId: String? = nil
    ) async throws -> UploadedFile {
        let cleanFileName = try Validation.requireNonEmpty(fileName, field: "fileName")
        let fields = makeUploadFields(folderId: folderId)
        let tempFile = try MultipartFileBuilder.buildFromStream(
            stream,
            fields: fields,
            fileName: cleanFileName,
            contentType: contentType,
            apiKey: apiKey
        )
        defer { tempFile.cleanup() }
        let server = try await getUploadServer()
        let uploadURL = try buildUploadURL(serverUrl: server.url)
        let response = try await transport.postMultipart(
            uploadURL: uploadURL,
            isReplayable: false,
            bodyFactory: { tempFile }
        )
        return try DoodStreamJSON.parseUploadedFile(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    /// Chains `GET /upload/server` + replayable streaming upload from a `streamFactory`.
    ///
    /// On `429`, retries reuse the fetched `uploadServerUrl` and call `streamFactory` fresh per attempt.
    public func uploadFile(
        fileName: String,
        contentType: String = "application/octet-stream",
        folderId: String? = nil,
        streamFactory: @escaping @Sendable () throws -> InputStream
    ) async throws -> UploadedFile {
        _ = try Validation.requireNonEmpty(fileName, field: "fileName")
        let server = try await getUploadServer()
        return try await uploadLocalFile(
            uploadServerUrl: server.url,
            fileName: fileName,
            contentType: contentType,
            folderId: folderId,
            streamFactory: streamFactory
        )
    }

    /// `GET /file/clone` (mutating — never retried on `5xx`, retried on `429`).
    public func cloneFile(
        fileCode: String,
        folderId: String? = nil
    ) async throws -> ClonedFile {
        let cleanCode = try Validation.requireNonEmpty(fileCode, field: "fileCode")
        var query: [(String, String)] = [
            ("key", apiKey),
            ("file_code", cleanCode)
        ]
        if let folderId {
            let trimmed = folderId.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                query.append(("fld_id", trimmed))
            }
        }
        let response = try await transport.get(
            path: "/file/clone",
            query: query,
            isIdempotent: false
        )
        return try DoodStreamJSON.parseClonedFile(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter)
    }

    private func makeUploadFields(folderId: String?) -> [(String, String)] {
        var fields: [(String, String)] = [("api_key", apiKey)]
        if let folderId {
            let trimmed = folderId.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                fields.append(("fld_id", trimmed))
            }
        }
        return fields
    }

    func buildUploadURL(serverUrl: String) throws -> URL {
        let cleanServer = try Validation.validateHttpUrl(serverUrl, field: "uploadServerUrl")
        let encodedKey = DoodStreamError.percentEncodeComponent(apiKey)
        let separator = cleanServer.contains("?") ? "&" : "?"
        let fullURLString = "\(cleanServer)\(separator)\(encodedKey)"
        guard let url = URL(string: fullURLString) else {
            throw DoodStreamError.makeValidation(
                field: "uploadServerUrl",
                message: "uploadServerUrl produced an invalid URL.",
                apiKey: apiKey
            )
        }
        return url
    }

    public var description: String { "UploadService()" }
    public var debugDescription: String { description }
}
