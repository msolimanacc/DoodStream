import Foundation

/// Assembles RFC 7578 `multipart/form-data` bodies directly to a unique temporary file
/// using fixed 64 KiB chunks so large uploads never buffer the entire file in RAM.
public enum MultipartFileBuilder {
    public static let chunkSize = 65_536

    public static func makeBoundary() -> String {
        "----DoodStreamBoundary\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
    }

    /// Streams a local file URL into a temporary multipart file.
    public static func buildFromFileURL(
        _ sourceURL: URL,
        fields: [(String, String)],
        fileName: String?,
        contentType: String,
        apiKey: String
    ) throws -> MultipartTempFile {
        guard sourceURL.isFileURL else {
            throw DoodStreamError.makeValidation(
                field: "fileURL",
                message: "fileURL must be a local file URL.",
                apiKey: apiKey
            )
        }
        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            throw DoodStreamError.makeValidation(
                field: "fileURL",
                message: "Upload file does not exist.",
                apiKey: apiKey
            )
        }
        let resolvedName = (fileName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? fileName
            : sourceURL.lastPathComponent
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: sourceURL)
        } catch {
            throw DoodStreamError.makeNetwork(
                message: "Unable to open upload file for reading: \(error.localizedDescription)",
                isTimeout: false,
                apiKey: apiKey
            )
        }
        defer { try? handle.close() }

        return try writeMultipartTempFile(
            fields: fields,
            fileName: resolvedName,
            contentType: contentType,
            apiKey: apiKey
        ) { writeChunk in
            while true {
                let data: Data?
                do {
                    data = try handle.read(upToCount: chunkSize)
                } catch {
                    throw DoodStreamError.makeNetwork(
                        message: "Failed reading upload file: \(error.localizedDescription)",
                        isTimeout: false,
                        apiKey: apiKey
                    )
                }
                guard let data, !data.isEmpty else {
                    break
                }
                try writeChunk(data)
            }
        }
    }

    /// Streams an `InputStream` into a temporary multipart file using 64 KiB chunks.
    public static func buildFromStream(
        _ stream: InputStream,
        fields: [(String, String)],
        fileName: String,
        contentType: String,
        apiKey: String
    ) throws -> MultipartTempFile {
        stream.open()
        defer { stream.close() }

        var buffer = [UInt8](repeating: 0, count: chunkSize)
        return try writeMultipartTempFile(
            fields: fields,
            fileName: fileName,
            contentType: contentType,
            apiKey: apiKey
        ) { writeChunk in
            while true {
                let bytesRead = buffer.withUnsafeMutableBufferPointer { ptr -> Int in
                    guard let base = ptr.baseAddress else {
                        return -1
                    }
                    return stream.read(base, maxLength: ptr.count)
                }
                if bytesRead < 0 {
                    let detail = stream.streamError?.localizedDescription ?? "Stream read failed."
                    throw DoodStreamError.makeNetwork(
                        message: "Failed reading upload stream: \(detail)",
                        isTimeout: false,
                        apiKey: apiKey
                    )
                }
                if bytesRead == 0 {
                    break
                }
                try writeChunk(Data(buffer[0..<bytesRead]))
            }
        }
    }

    private static func writeMultipartTempFile(
        fields: [(String, String)],
        fileName: String?,
        contentType: String,
        apiKey: String,
        writeBody: ((Data) throws -> Void) throws -> Void
    ) throws -> MultipartTempFile {
        let boundary = makeBoundary()
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("doodstream-upload-\(UUID().uuidString).multipart")

        guard FileManager.default.createFile(atPath: tempURL.path, contents: nil, attributes: nil) else {
            throw DoodStreamError.makeNetwork(
                message: "Unable to create temporary multipart upload file.",
                isTimeout: false,
                apiKey: apiKey
            )
        }

        do {
            let outputHandle = try FileHandle(forWritingTo: tempURL)
            var closed = false
            defer {
                if !closed {
                    try? outputHandle.close()
                }
            }

            var totalBytes: Int64 = 0
            let writeData: (Data) throws -> Void = { data in
                guard !data.isEmpty else { return }
                try outputHandle.write(contentsOf: data)
                totalBytes += Int64(data.count)
            }

            // Form fields (CR/LF stripped from values)
            for (name, value) in fields {
                let safeName = ApiKeyRedactor.stripCrLf(name)
                let safeValue = ApiKeyRedactor.stripCrLf(value)
                var part = "--\(boundary)\r\n"
                part += "Content-Disposition: form-data; name=\"\(safeName)\"\r\n\r\n"
                part += "\(safeValue)\r\n"
                try writeData(Data(part.utf8))
            }

            // File part header (control chars stripped, backslash escaped before quote)
            let safeFileName = ApiKeyRedactor.escapeMultipartFilename(fileName)
            let safeContentType = ApiKeyRedactor.sanitizeHeaderValue(
                contentType,
                fallback: "application/octet-stream"
            )
            var fileHeader = "--\(boundary)\r\n"
            fileHeader += "Content-Disposition: form-data; name=\"file\"; filename=\"\(safeFileName)\"\r\n"
            fileHeader += "Content-Type: \(safeContentType)\r\n\r\n"
            try writeData(Data(fileHeader.utf8))

            // Stream file payload in chunks
            try writeBody(writeData)

            // Closing boundary
            let closing = "\r\n--\(boundary)--\r\n"
            try writeData(Data(closing.utf8))

            try outputHandle.close()
            closed = true

            return MultipartTempFile(
                fileURL: tempURL,
                contentType: "multipart/form-data; boundary=\(boundary)",
                contentLength: totalBytes
            )
        } catch let error as DoodStreamError {
            try? FileManager.default.removeItem(at: tempURL)
            throw error
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            throw DoodStreamError.makeNetwork(
                message: "Failed assembling multipart upload body: \(error.localizedDescription)",
                isTimeout: false,
                apiKey: apiKey
            )
        }
    }
}
