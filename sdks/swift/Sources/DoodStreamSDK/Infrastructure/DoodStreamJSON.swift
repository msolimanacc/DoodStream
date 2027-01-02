import Foundation

/// Pure-Swift RFC 8259 JSON value avoiding `NSNumber`/`Bool` bridging pitfalls across Apple and Linux.
enum JSONValue: Sendable, Equatable {
    case null
    case bool(Bool)
    case int(Int64)
    case number(String)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    var isNull: Bool {
        if case .null = self { return true }
        return false
    }

    var objectValue: [String: JSONValue]? {
        if case let .object(value) = self { return value }
        return nil
    }

    var arrayValue: [JSONValue]? {
        if case let .array(value) = self { return value }
        return nil
    }

    var stringValue: String? {
        if case let .string(value) = self { return value }
        return nil
    }

    /// Converts primitive scalars to their string representation (`nil` for null/object/array).
    var scalarString: String? {
        switch self {
        case let .string(value):
            return value
        case let .int(value):
            return String(value)
        case let .number(value):
            return value
        case let .bool(value):
            return value ? "true" : "false"
        case .null, .array, .object:
            return nil
        }
    }

    static func parse(_ input: String) -> JSONValue? {
        var parser = JSONParser(bytes: Array(input.utf8))
        return parser.parseRoot()
    }

    func toCompactJSONString() -> String {
        switch self {
        case .null:
            return "null"
        case let .bool(value):
            return value ? "true" : "false"
        case let .int(value):
            return String(value)
        case let .number(value):
            return value
        case let .string(value):
            return Self.quoteString(value)
        case let .array(items):
            return "[" + items.map { $0.toCompactJSONString() }.joined(separator: ",") + "]"
        case let .object(map):
            let pairs = map.keys.sorted().map { key in
                Self.quoteString(key) + ":" + (map[key]?.toCompactJSONString() ?? "null")
            }
            return "{" + pairs.joined(separator: ",") + "}"
        }
    }

    private static func quoteString(_ value: String) -> String {
        var out = "\""
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 0x22: out += "\\\""
            case 0x5C: out += "\\\\"
            case 0x08: out += "\\b"
            case 0x0C: out += "\\f"
            case 0x0A: out += "\\n"
            case 0x0D: out += "\\r"
            case 0x09: out += "\\t"
            case 0x00..<0x20:
                let hex = String(scalar.value, radix: 16, uppercase: false)
                out += "\\u" + String(repeating: "0", count: max(0, 4 - hex.count)) + hex
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        out += "\""
        return out
    }
}

private struct JSONParser {
    let bytes: [UInt8]
    var index: Int = 0
    var depth: Int = 0
    private static let maxDepth = 128

    mutating func parseRoot() -> JSONValue? {
        skipWhitespace()
        guard let value = parseValue() else {
            return nil
        }
        skipWhitespace()
        return index == bytes.count ? value : nil
    }

    private mutating func skipWhitespace() {
        while index < bytes.count {
            switch bytes[index] {
            case 0x20, 0x09, 0x0A, 0x0D:
                index += 1
            default:
                return
            }
        }
    }

    private mutating func parseValue() -> JSONValue? {
        skipWhitespace()
        guard index < bytes.count else {
            return nil
        }
        switch bytes[index] {
        case 0x7B: return parseObject() // '{'
        case 0x5B: return parseArray()  // '['
        case 0x22: // '"'
            guard let string = parseString() else { return nil }
            return .string(string)
        case 0x74: return parseLiteral("true", value: .bool(true))
        case 0x66: return parseLiteral("false", value: .bool(false))
        case 0x6E: return parseLiteral("null", value: .null)
        case 0x2D, 0x30...0x39: return parseNumber()
        default: return nil
        }
    }

    private mutating func parseLiteral(_ literal: StaticString, value: JSONValue) -> JSONValue? {
        let count = literal.utf8CodeUnitCount
        guard index + count <= bytes.count else {
            return nil
        }
        let matched = literal.withUTF8Buffer { buf -> Bool in
            for i in 0..<count {
                if bytes[index + i] != buf[i] {
                    return false
                }
            }
            return true
        }
        guard matched else {
            return nil
        }
        index += count
        return value
    }

    private mutating func parseObject() -> JSONValue? {
        depth += 1
        guard depth <= Self.maxDepth else { return nil }
        defer { depth -= 1 }

        index += 1 // consume '{'
        skipWhitespace()
        var result: [String: JSONValue] = [:]
        if index < bytes.count && bytes[index] == 0x7D { // '}'
            index += 1
            return .object(result)
        }
        while true {
            skipWhitespace()
            guard index < bytes.count, bytes[index] == 0x22, let key = parseString() else {
                return nil
            }
            skipWhitespace()
            guard index < bytes.count, bytes[index] == 0x3A else { // ':'
                return nil
            }
            index += 1
            guard let value = parseValue() else {
                return nil
            }
            result[key] = value
            skipWhitespace()
            guard index < bytes.count else {
                return nil
            }
            if bytes[index] == 0x7D { // '}'
                index += 1
                return .object(result)
            }
            if bytes[index] == 0x2C { // ','
                index += 1
                continue
            }
            return nil
        }
    }

    private mutating func parseArray() -> JSONValue? {
        depth += 1
        guard depth <= Self.maxDepth else { return nil }
        defer { depth -= 1 }

        index += 1 // consume '['
        skipWhitespace()
        var result: [JSONValue] = []
        if index < bytes.count && bytes[index] == 0x5D { // ']'
            index += 1
            return .array(result)
        }
        while true {
            guard let value = parseValue() else {
                return nil
            }
            result.append(value)
            skipWhitespace()
            guard index < bytes.count else {
                return nil
            }
            if bytes[index] == 0x5D { // ']'
                index += 1
                return .array(result)
            }
            if bytes[index] == 0x2C { // ','
                index += 1
                continue
            }
            return nil
        }
    }

    private mutating func parseString() -> String? {
        index += 1 // consume opening '"'
        var out: [UInt8] = []
        while index < bytes.count {
            let b = bytes[index]
            index += 1
            if b == 0x22 { // '"'
                return String(decoding: out, as: UTF8.self)
            }
            if b < 0x20 {
                return nil // unescaped control character
            }
            if b == 0x5C { // '\\'
                guard index < bytes.count else { return nil }
                let esc = bytes[index]
                index += 1
                switch esc {
                case 0x22: out.append(0x22) // "
                case 0x5C: out.append(0x5C) // \
                case 0x2F: out.append(0x2F) // /
                case 0x62: out.append(0x08) // b
                case 0x66: out.append(0x0C) // f
                case 0x6E: out.append(0x0A) // n
                case 0x72: out.append(0x0D) // r
                case 0x74: out.append(0x09) // t
                case 0x75: // uXXXX
                    guard let codeUnit = parseHex4() else { return nil }
                    if (0xD800...0xDBFF).contains(codeUnit) {
                        guard index + 1 < bytes.count,
                              bytes[index] == 0x5C,
                              bytes[index + 1] == 0x75 else {
                            return nil
                        }
                        index += 2
                        guard let low = parseHex4(), (0xDC00...0xDFFF).contains(low) else {
                            return nil
                        }
                        let combined = 0x10000 + ((UInt32(codeUnit) - 0xD800) << 10) + (UInt32(low) - 0xDC00)
                        guard let scalar = UnicodeScalar(combined) else { return nil }
                        out.append(contentsOf: String(scalar).utf8)
                    } else if (0xDC00...0xDFFF).contains(codeUnit) {
                        return nil
                    } else {
                        guard let scalar = UnicodeScalar(UInt32(codeUnit)) else { return nil }
                        out.append(contentsOf: String(scalar).utf8)
                    }
                default:
                    return nil
                }
            } else {
                out.append(b)
            }
        }
        return nil
    }

    private mutating func parseHex4() -> UInt16? {
        guard index + 4 <= bytes.count else { return nil }
        var value: UInt16 = 0
        for _ in 0..<4 {
            let b = bytes[index]
            index += 1
            value <<= 4
            switch b {
            case 0x30...0x39: value |= UInt16(b - 0x30)
            case 0x41...0x46: value |= UInt16(b - 0x41 + 10)
            case 0x61...0x66: value |= UInt16(b - 0x61 + 10)
            default: return nil
            }
        }
        return value
    }

    private mutating func parseNumber() -> JSONValue? {
        let start = index
        if index < bytes.count && bytes[index] == 0x2D { // '-'
            index += 1
        }
        guard index < bytes.count else { return nil }
        if bytes[index] == 0x30 { // '0'
            index += 1
        } else if bytes[index] >= 0x31 && bytes[index] <= 0x39 {
            while index < bytes.count && bytes[index] >= 0x30 && bytes[index] <= 0x39 {
                index += 1
            }
        } else {
            return nil
        }

        var isFloat = false
        if index < bytes.count && bytes[index] == 0x2E { // '.'
            isFloat = true
            index += 1
            let fracStart = index
            while index < bytes.count && bytes[index] >= 0x30 && bytes[index] <= 0x39 {
                index += 1
            }
            if index == fracStart { return nil }
        }
        if index < bytes.count && (bytes[index] == 0x65 || bytes[index] == 0x45) { // e / E
            isFloat = true
            index += 1
            if index < bytes.count && (bytes[index] == 0x2B || bytes[index] == 0x2D) {
                index += 1
            }
            let expStart = index
            while index < bytes.count && bytes[index] >= 0x30 && bytes[index] <= 0x39 {
                index += 1
            }
            if index == expStart { return nil }
        }

        let token = String(decoding: bytes[start..<index], as: UTF8.self)
        if !isFloat, let intValue = Int64(token) {
            return .int(intValue)
        }
        return .number(token)
    }
}

/// Strict JSON envelope validator and normalizer for all 21 DoodStream API operations.
public enum DoodStreamJSON {
    private static let overrideAllowlist: Set<Int> = [401, 403, 404, 429]
    private static let authPhrases: [String] = ["invalid key", "invalid api key", "wrong auth"]

    struct ParsedEnvelope {
        let root: [String: JSONValue]
        let metadata: ResponseMetadata
    }

    public static func tryReadEnvelopeStatus(_ body: String?) -> Int? {
        guard let body else { return nil }
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"), let obj = JSONValue.parse(trimmed)?.objectValue else {
            return nil
        }
        return parseStatusCode(obj["status"])
    }

    /// Resolves the effective HTTP/API status code matching `parseEnvelope`'s exact override rules:
    /// - On HTTP 2xx (or sentinel `<= 0`), valid envelope status overrides HTTP status.
    /// - On non-2xx HTTP status (including `3xx`), envelope status overrides ONLY when in `{401, 403, 404, 429}`.
    public static func effectiveStatus(for response: HttpResponse) -> Int {
        let httpStatus = response.statusCode
        let envStatus = tryReadEnvelopeStatus(response.body)
        if httpStatus <= 0 {
            return envStatus ?? 200
        }
        if (200...299).contains(httpStatus) {
            return envStatus ?? httpStatus
        }
        if let envStatus, overrideAllowlist.contains(envStatus) {
            return envStatus
        }
        return httpStatus
    }

    public static func isRateLimited(_ response: HttpResponse) -> Bool {
        effectiveStatus(for: response) == 429
    }

    static func parseEnvelope(
        _ response: HttpResponse,
        apiKey: String,
        maxRetryAfter: TimeInterval = ApiKeyRedactor.defaultMaxRetryAfter
    ) throws -> ParsedEnvelope {
        let trimmed = response.body.trimmingCharacters(in: .whitespacesAndNewlines)
        let cappedRetryAfter = ApiKeyRedactor.capRetryAfter(response.retryAfter, maxRetryAfter: maxRetryAfter)

        guard !trimmed.isEmpty, trimmed.hasPrefix("{"),
              let root = JSONValue.parse(trimmed)?.objectValue else {
            throw nonJsonError(response, apiKey: apiKey, retryAfter: cappedRetryAfter)
        }

        let apiMsg = ApiKeyRedactor.redact(readString(root, keys: ["msg"]), apiKey: apiKey)
        let serverTime = readNullableString(root, keys: ["server_time"])
        let snippet = ApiKeyRedactor.createSnippet(response.body, apiKey: apiKey)
        let envStatus = parseStatusCode(root["status"])
        let httpStatus = response.statusCode

        guard let envStatus else {
            let effective = httpStatus > 0 ? httpStatus : 200
            let is2xx = httpStatus <= 0 || (200...299).contains(httpStatus)
            let statusMissingOrNull = root["status"]?.isNull ?? true

            if httpStatus == 401 || httpStatus == 403 || (is2xx && statusMissingOrNull && isAuthFailureMsg(apiMsg)) {
                let message = apiMsg.isEmpty ? "Authentication failed." : apiMsg
                throw DoodStreamError.makeAuthentication(
                    statusCode: effective,
                    message: message,
                    apiMessage: apiMsg,
                    serverTime: serverTime,
                    responseSnippet: snippet,
                    apiKey: apiKey
                )
            }
            if httpStatus == 429 {
                throw DoodStreamError.makeRateLimit(
                    statusCode: 429,
                    message: firstNonEmpty([apiMsg, snippet, "Too Many Requests"]),
                    apiMessage: apiMsg,
                    serverTime: serverTime,
                    responseSnippet: snippet,
                    retryAfter: cappedRetryAfter,
                    apiKey: apiKey
                )
            }
            if httpStatus == 404 {
                throw DoodStreamError.makeNotFound(
                    statusCode: 404,
                    message: firstNonEmpty([apiMsg, snippet, "Not Found"]),
                    apiMessage: apiMsg,
                    serverTime: serverTime,
                    responseSnippet: snippet,
                    apiKey: apiKey
                )
            }
            let message = snippet.isEmpty
                ? "Response envelope is missing a valid integer status."
                : "Response envelope is missing a valid integer status. Body: \(snippet)"
            throw DoodStreamError.makeAPI(
                statusCode: effective,
                message: message,
                apiMessage: apiMsg,
                serverTime: serverTime,
                responseSnippet: snippet,
                apiKey: apiKey
            )
        }

        // All non-2xx HTTP statuses (including 3xx) are non-2xx.
        // Overridden by envelope status ONLY when envelope status is in {401, 403, 404, 429}.
        if httpStatus > 0 && (httpStatus < 200 || httpStatus >= 300) {
            let effective = overrideAllowlist.contains(envStatus) ? envStatus : httpStatus
            throw mapEnvelopeError(
                status: effective,
                apiMsg: apiMsg,
                serverTime: serverTime,
                snippet: snippet,
                apiKey: apiKey,
                retryAfter: cappedRetryAfter
            )
        }

        if envStatus != 200 {
            throw mapEnvelopeError(
                status: envStatus,
                apiMsg: apiMsg,
                serverTime: serverTime,
                snippet: snippet,
                apiKey: apiKey,
                retryAfter: cappedRetryAfter
            )
        }

        return ParsedEnvelope(
            root: root,
            metadata: ResponseMetadata(status: envStatus, msg: apiMsg, serverTime: serverTime)
        )
    }

    // MARK: - 21 Operation Normalizers

    public static func parseAccountInfo(
        _ response: HttpResponse,
        apiKey: String,
        maxRetryAfter: TimeInterval = ApiKeyRedactor.defaultMaxRetryAfter
    ) throws -> AccountInfo {
        let root = try parseEnvelope(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter).root
        let obj = try requireObject(root["result"], apiKey: apiKey, label: "account/info result")
        let storageUsed = try readInt64(obj, apiKey: apiKey, key: "storage_used")
        var storageLeft: Int64?
        var isUnlimited = false
        if let leftNode = obj["storage_left"], !leftNode.isNull {
            if let text = leftNode.stringValue, text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "unlimited" {
                isUnlimited = true
            } else {
                storageLeft = try parseInt64(leftNode, apiKey: apiKey, key: "storage_left")
            }
        }
        return AccountInfo(
            email: readString(obj, keys: ["email"]),
            balance: readString(obj, keys: ["balance"]),
            storageUsed: storageUsed,
            storageLeft: storageLeft,
            isStorageUnlimited: isUnlimited,
            premiumExpire: readNullableString(obj, keys: ["premim_expire", "premium_expire"])
        )
    }

    public static func parseAccountStats(
        _ response: HttpResponse,
        apiKey: String,
        maxRetryAfter: TimeInterval = ApiKeyRedactor.defaultMaxRetryAfter
    ) throws -> [AccountStat] {
        let root = try parseEnvelope(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter).root
        guard let res = root["result"], !res.isNull else {
            return []
        }
        if let obj = res.objectValue {
            if obj.isEmpty {
                return []
            }
            let snippet = ApiKeyRedactor.createSnippet(res.toCompactJSONString(), apiKey: apiKey)
            throw DoodStreamError.makeAPI(
                statusCode: 200,
                message: "Unexpected non-empty object for account/stats result.",
                responseSnippet: snippet,
                apiKey: apiKey
            )
        }
        let arr = try requireArray(res, apiKey: apiKey, label: "account/stats result")
        return try arr.map { item in
            let obj = try requireObject(item, apiKey: apiKey, label: "account stat")
            return AccountStat(
                day: readString(obj, keys: ["day"]),
                views: try readInt64(obj, apiKey: apiKey, key: "views"),
                downloads: try readInt64(obj, apiKey: apiKey, key: "downloads"),
                profitViews: readString(obj, keys: ["profit_views"]),
                profitTotal: readString(obj, keys: ["profit_total"])
            )
        }
    }

    public static func parseDmcaList(
        _ response: HttpResponse,
        apiKey: String,
        maxRetryAfter: TimeInterval = ApiKeyRedactor.defaultMaxRetryAfter
    ) throws -> [DmcaItem] {
        let root = try parseEnvelope(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter).root
        guard let res = root["result"], !res.isNull else {
            return []
        }
        return try requireArray(res, apiKey: apiKey, label: "dmca/list result").map { item in
            let obj = try requireObject(item, apiKey: apiKey, label: "dmca item")
            return DmcaItem(
                fileCode: readString(obj, keys: ["file_code", "filecode"]),
                folderId: readString(obj, keys: ["fld_id", "folder_id"]),
                reportedOn: readString(obj, keys: ["reported_on"]),
                disabledOn: readString(obj, keys: ["disabled_on"]),
                protectedEmbed: readString(obj, keys: ["protected_embed"]),
                protectedDownload: readString(obj, keys: ["protected_download", "protected_dl"])
            )
        }
    }

    public static func parseUploadServer(
        _ response: HttpResponse,
        apiKey: String,
        maxRetryAfter: TimeInterval = ApiKeyRedactor.defaultMaxRetryAfter
    ) throws -> UploadServer {
        let root = try parseEnvelope(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter).root
        let url = readString(root, keys: ["result"]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else {
            throw DoodStreamError.makeAPI(
                statusCode: 200,
                message: "upload/server returned an empty upload server URL.",
                apiKey: apiKey
            )
        }
        return UploadServer(url: url)
    }

    public static func parseUploadedFile(
        _ response: HttpResponse,
        apiKey: String,
        maxRetryAfter: TimeInterval = ApiKeyRedactor.defaultMaxRetryAfter
    ) throws -> UploadedFile {
        let root = try parseEnvelope(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter).root
        let res = root["result"]
        let obj: [String: JSONValue]
        if let arr = res?.arrayValue, let first = arr.first {
            obj = try requireObject(first, apiKey: apiKey, label: "upload result[0]")
        } else if let dict = res?.objectValue {
            obj = dict
        } else {
            throw DoodStreamError.makeAPI(
                statusCode: 200,
                message: "upload returned an empty or invalid result.",
                responseSnippet: ApiKeyRedactor.createSnippet(response.body, apiKey: apiKey),
                apiKey: apiKey
            )
        }
        return UploadedFile(
            downloadUrl: readString(obj, keys: ["download_url"]),
            singleImg: readString(obj, keys: ["single_img"]),
            status: try readInt(obj, apiKey: apiKey, key: "status", defaultValue: 200),
            fileCode: readString(obj, keys: ["filecode", "file_code"]),
            splashImg: readString(obj, keys: ["splash_img"]),
            canPlay: readBool(obj, key: "canplay"),
            size: try readInt64(obj, apiKey: apiKey, key: "size"),
            length: try readInt64(obj, apiKey: apiKey, key: "length"),
            uploaded: readString(obj, keys: ["uploaded"]),
            protectedEmbed: readString(obj, keys: ["protected_embed"]),
            protectedDownload: readString(obj, keys: ["protected_dl", "protected_download"]),
            title: readString(obj, keys: ["title"])
        )
    }

    public static func parseClonedFile(
        _ response: HttpResponse,
        apiKey: String,
        maxRetryAfter: TimeInterval = ApiKeyRedactor.defaultMaxRetryAfter
    ) throws -> ClonedFile {
        let root = try parseEnvelope(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter).root
        let obj = try requireObject(root["result"], apiKey: apiKey, label: "file/clone result")
        return ClonedFile(
            embedUrl: readString(obj, keys: ["embed_url"]),
            downloadUrl: readString(obj, keys: ["download_url"]),
            protectedDownload: readString(obj, keys: ["protected_download", "protected_dl"]),
            protectedEmbed: readString(obj, keys: ["protected_embed"]),
            fileCode: readString(obj, keys: ["filecode", "file_code"])
        )
    }

    public static func parseRemoteUploadAdded(
        _ response: HttpResponse,
        apiKey: String,
        maxRetryAfter: TimeInterval = ApiKeyRedactor.defaultMaxRetryAfter
    ) throws -> RemoteUploadAdded {
        let root = try parseEnvelope(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter).root
        let obj = try requireObject(root["result"], apiKey: apiKey, label: "upload/url result")
        return RemoteUploadAdded(
            fileCode: readString(obj, keys: ["filecode", "file_code"]),
            newTitle: readString(root, keys: ["new_title"]),
            totalSlots: try readInt64(root, apiKey: apiKey, key: "total_slots"),
            usedSlots: try readInt64(root, apiKey: apiKey, key: "used_slots")
        )
    }

    public static func parseRemoteUploadList(
        _ response: HttpResponse,
        apiKey: String,
        maxRetryAfter: TimeInterval = ApiKeyRedactor.defaultMaxRetryAfter
    ) throws -> [RemoteUploadItem] {
        let root = try parseEnvelope(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter).root
        guard let res = root["result"], !res.isNull else {
            return []
        }
        return try requireArray(res, apiKey: apiKey, label: "urlupload list result").map { item in
            let obj = try requireObject(item, apiKey: apiKey, label: "remote upload item")
            return RemoteUploadItem(
                bytesTotal: try readInt64(obj, apiKey: apiKey, key: "bytes_total"),
                created: readString(obj, keys: ["created"]),
                remoteUrl: readString(obj, keys: ["remote_url"]),
                status: readString(obj, keys: ["status"]),
                fileCode: readString(obj, keys: ["file_code", "filecode"]),
                bytesDownloaded: try readInt64(obj, apiKey: apiKey, key: "bytes_downloaded"),
                folderId: readString(obj, keys: ["folder_id", "fld_id"])
            )
        }
    }

    public static func parseRemoteUploadSlots(
        _ response: HttpResponse,
        apiKey: String,
        maxRetryAfter: TimeInterval = ApiKeyRedactor.defaultMaxRetryAfter
    ) throws -> RemoteUploadSlots {
        let root = try parseEnvelope(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter).root
        return RemoteUploadSlots(
            totalSlots: try readInt64(root, apiKey: apiKey, key: "total_slots"),
            usedSlots: try readInt64(root, apiKey: apiKey, key: "used_slots")
        )
    }

    public static func parseRemoteUploadActionResult(
        _ response: HttpResponse,
        apiKey: String,
        maxRetryAfter: TimeInterval = ApiKeyRedactor.defaultMaxRetryAfter
    ) throws -> RemoteUploadActionResult {
        let meta = try parseEnvelope(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter).metadata
        return RemoteUploadActionResult(msg: meta.msg, status: meta.status, serverTime: meta.serverTime)
    }

    public static func parseCreatedFolder(
        _ response: HttpResponse,
        apiKey: String,
        maxRetryAfter: TimeInterval = ApiKeyRedactor.defaultMaxRetryAfter
    ) throws -> CreatedFolder {
        let root = try parseEnvelope(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter).root
        let obj = try requireObject(root["result"], apiKey: apiKey, label: "folder/create result")
        return CreatedFolder(folderId: readString(obj, keys: ["fld_id", "folder_id"]))
    }

    public static func parseBooleanResult(
        _ response: HttpResponse,
        apiKey: String,
        maxRetryAfter: TimeInterval = ApiKeyRedactor.defaultMaxRetryAfter
    ) throws -> Bool {
        let root = try parseEnvelope(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter).root
        return parseBoolValue(root["result"])
    }

    public static func parseFolderContents(
        _ response: HttpResponse,
        apiKey: String,
        maxRetryAfter: TimeInterval = ApiKeyRedactor.defaultMaxRetryAfter
    ) throws -> FolderContents {
        let root = try parseEnvelope(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter).root
        let obj = try requireObject(root["result"], apiKey: apiKey, label: "folder/list result")

        let folders: [FolderItem]
        if let foldersNode = obj["folders"], !foldersNode.isNull {
            folders = try requireArray(foldersNode, apiKey: apiKey, label: "folder/list folders").map { item in
                let f = try requireObject(item, apiKey: apiKey, label: "folder item")
                return FolderItem(
                    name: readString(f, keys: ["name"]),
                    code: readString(f, keys: ["code"]),
                    folderId: readString(f, keys: ["fld_id", "folder_id"])
                )
            }
        } else {
            folders = []
        }

        let files: [FileListItem]
        if let filesNode = obj["files"], !filesNode.isNull {
            files = try requireArray(filesNode, apiKey: apiKey, label: "folder/list files").map {
                try parseFileListItem($0, apiKey: apiKey)
            }
        } else {
            files = []
        }

        return FolderContents(folders: folders, files: files)
    }

    public static func parseFileListPage(
        _ response: HttpResponse,
        apiKey: String,
        maxRetryAfter: TimeInterval = ApiKeyRedactor.defaultMaxRetryAfter
    ) throws -> FileListPage {
        let root = try parseEnvelope(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter).root
        let obj = try requireObject(root["result"], apiKey: apiKey, label: "file/list result")

        let files: [FileListItem]
        if let filesNode = obj["files"], !filesNode.isNull {
            files = try requireArray(filesNode, apiKey: apiKey, label: "file/list files").map {
                try parseFileListItem($0, apiKey: apiKey)
            }
        } else {
            files = []
        }

        return FileListPage(
            totalPages: try readInt(obj, apiKey: apiKey, key: "total_pages"),
            resultsTotal: try readInt64(obj, apiKey: apiKey, key: "results_total"),
            results: try readInt(obj, apiKey: apiKey, key: "results"),
            files: files
        )
    }

    public static func parseFileStatusList(
        _ response: HttpResponse,
        apiKey: String,
        maxRetryAfter: TimeInterval = ApiKeyRedactor.defaultMaxRetryAfter
    ) throws -> [FileStatusItem] {
        let root = try parseEnvelope(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter).root
        guard let res = root["result"], !res.isNull else {
            return []
        }
        return try requireArray(res, apiKey: apiKey, label: "file/check result").map { item in
            let obj = try requireObject(item, apiKey: apiKey, label: "file status item")
            return FileStatusItem(
                status: readString(obj, keys: ["status"]),
                fileCode: readString(obj, keys: ["filecode", "file_code"])
            )
        }
    }

    public static func parseFileInfoList(
        _ response: HttpResponse,
        apiKey: String,
        maxRetryAfter: TimeInterval = ApiKeyRedactor.defaultMaxRetryAfter
    ) throws -> [FileInfoItem] {
        let root = try parseEnvelope(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter).root
        guard let res = root["result"], !res.isNull else {
            return []
        }
        return try requireArray(res, apiKey: apiKey, label: "file/info result").map { item in
            let obj = try requireObject(item, apiKey: apiKey, label: "file info item")
            return FileInfoItem(
                singleImg: readString(obj, keys: ["single_img"]),
                status: try readInt(obj, apiKey: apiKey, key: "status", defaultValue: 200),
                fileCode: readString(obj, keys: ["filecode", "file_code"]),
                splashImg: readString(obj, keys: ["splash_img"]),
                canPlay: readBool(obj, key: "canplay"),
                size: try readInt64(obj, apiKey: apiKey, key: "size"),
                views: try readInt64(obj, apiKey: apiKey, key: "views"),
                length: try readInt64(obj, apiKey: apiKey, key: "length"),
                uploaded: readString(obj, keys: ["uploaded"]),
                lastView: readNullableString(obj, keys: ["last_view"]),
                protectedEmbed: readString(obj, keys: ["protected_embed"]),
                protectedDownload: readString(obj, keys: ["protected_dl", "protected_download"]),
                title: readString(obj, keys: ["title"])
            )
        }
    }

    public static func parseFileImageList(
        _ response: HttpResponse,
        apiKey: String,
        maxRetryAfter: TimeInterval = ApiKeyRedactor.defaultMaxRetryAfter
    ) throws -> [FileImageItem] {
        let root = try parseEnvelope(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter).root
        guard let res = root["result"], !res.isNull else {
            return []
        }
        return try requireArray(res, apiKey: apiKey, label: "file/image result").map { item in
            let obj = try requireObject(item, apiKey: apiKey, label: "file image item")
            return FileImageItem(
                status: try readInt(obj, apiKey: apiKey, key: "status", defaultValue: 200),
                fileCode: readString(obj, keys: ["filecode", "file_code"]),
                title: readString(obj, keys: ["title"]),
                singleImg: readString(obj, keys: ["single_img"]),
                thumbImg: readString(obj, keys: ["thumb_img"]),
                splashImg: readString(obj, keys: ["splash_img"])
            )
        }
    }

    public static func parseSearchVideos(
        _ response: HttpResponse,
        apiKey: String,
        maxRetryAfter: TimeInterval = ApiKeyRedactor.defaultMaxRetryAfter
    ) throws -> [FileListItem] {
        let root = try parseEnvelope(response, apiKey: apiKey, maxRetryAfter: maxRetryAfter).root
        guard let res = root["result"], !res.isNull else {
            return []
        }
        if let arr = res.arrayValue {
            return try arr.map { try parseFileListItem($0, apiKey: apiKey) }
        }
        if let obj = res.objectValue, obj.isEmpty {
            return []
        }
        if let text = res.stringValue {
            let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if normalized.isEmpty || normalized == "true" || normalized == "false" {
                return []
            }
        }
        let snippet = ApiKeyRedactor.createSnippet(res.toCompactJSONString(), apiKey: apiKey)
        throw DoodStreamError.makeAPI(
            statusCode: 200,
            message: "Unexpected search/videos result value. Body: \(snippet)",
            responseSnippet: snippet,
            apiKey: apiKey
        )
    }

    // MARK: - Helpers

    private static func parseFileListItem(_ value: JSONValue, apiKey: String) throws -> FileListItem {
        let obj = try requireObject(value, apiKey: apiKey, label: "file list item")
        return FileListItem(
            downloadUrl: readString(obj, keys: ["download_url"]),
            singleImg: readString(obj, keys: ["single_img"]),
            fileCode: readString(obj, keys: ["file_code", "filecode"]),
            canPlay: readBool(obj, key: "canplay"),
            length: try readInt64(obj, apiKey: apiKey, key: "length"),
            views: try readInt64(obj, apiKey: apiKey, key: "views"),
            uploaded: readString(obj, keys: ["uploaded"]),
            isPublic: readBool(obj, key: "public"),
            folderId: readString(obj, keys: ["fld_id", "folder_id"]),
            title: readString(obj, keys: ["title"])
        )
    }

    private static func nonJsonError(
        _ response: HttpResponse,
        apiKey: String,
        retryAfter: TimeInterval?
    ) -> DoodStreamError {
        let status = response.statusCode
        let snippet = ApiKeyRedactor.createSnippet(response.body, apiKey: apiKey)
        switch status {
        case 401, 403:
            let message = snippet.isEmpty
                ? "HTTP \(status) authentication failed."
                : "HTTP \(status) authentication failed: \(snippet)"
            return DoodStreamError.makeAuthentication(
                statusCode: status,
                message: message,
                responseSnippet: snippet,
                apiKey: apiKey
            )
        case 404:
            let message = snippet.isEmpty
                ? "HTTP 404 Not Found."
                : "HTTP 404 Not Found: \(snippet)"
            return DoodStreamError.makeNotFound(
                statusCode: 404,
                message: message,
                responseSnippet: snippet,
                apiKey: apiKey
            )
        case 429:
            let message = snippet.isEmpty
                ? "HTTP 429 Too Many Requests."
                : "HTTP 429 Too Many Requests: \(snippet)"
            return DoodStreamError.makeRateLimit(
                statusCode: 429,
                message: message,
                responseSnippet: snippet,
                retryAfter: retryAfter,
                apiKey: apiKey
            )
        default:
            let message = snippet.isEmpty
                ? "HTTP \(status) non-JSON response."
                : "HTTP \(status) non-JSON response: \(snippet)"
            return DoodStreamError.makeAPI(
                statusCode: status,
                message: message,
                responseSnippet: snippet,
                apiKey: apiKey
            )
        }
    }

    private static func mapEnvelopeError(
        status: Int,
        apiMsg: String,
        serverTime: String?,
        snippet: String,
        apiKey: String,
        retryAfter: TimeInterval?
    ) -> DoodStreamError {
        switch status {
        case 401, 403:
            return DoodStreamError.makeAuthentication(
                statusCode: status,
                message: firstNonEmpty([apiMsg, snippet, "Authentication failed."]),
                apiMessage: apiMsg,
                serverTime: serverTime,
                responseSnippet: snippet,
                apiKey: apiKey
            )
        case 404:
            return DoodStreamError.makeNotFound(
                statusCode: 404,
                message: firstNonEmpty([apiMsg, snippet, "Not Found"]),
                apiMessage: apiMsg,
                serverTime: serverTime,
                responseSnippet: snippet,
                apiKey: apiKey
            )
        case 429:
            return DoodStreamError.makeRateLimit(
                statusCode: 429,
                message: firstNonEmpty([apiMsg, snippet, "Too Many Requests"]),
                apiMessage: apiMsg,
                serverTime: serverTime,
                responseSnippet: snippet,
                retryAfter: retryAfter,
                apiKey: apiKey
            )
        default:
            return DoodStreamError.makeAPI(
                statusCode: status,
                message: firstNonEmpty([apiMsg, snippet, "API error (status \(status))."]),
                apiMessage: apiMsg,
                serverTime: serverTime,
                responseSnippet: snippet,
                apiKey: apiKey
            )
        }
    }

    private static func isAuthFailureMsg(_ apiMsg: String) -> Bool {
        let lower = apiMsg.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return authPhrases.contains { lower.contains($0) }
    }

    private static func parseStatusCode(_ value: JSONValue?) -> Int? {
        guard let value else { return nil }
        switch value {
        case let .int(intValue):
            return Int(exactly: intValue)
        case let .string(text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard ApiKeyRedactor.isPureASCIISignedInt(trimmed) else { return nil }
            return Int(trimmed)
        case .bool, .null, .number, .array, .object:
            return nil
        }
    }

    private static func requireObject(_ value: JSONValue?, apiKey: String, label: String) throws -> [String: JSONValue] {
        if let obj = value?.objectValue {
            return obj
        }
        let snippet = ApiKeyRedactor.createSnippet(value?.toCompactJSONString(), apiKey: apiKey)
        throw DoodStreamError.makeAPI(
            statusCode: 200,
            message: "Expected JSON object for \(label).",
            responseSnippet: snippet,
            apiKey: apiKey
        )
    }

    private static func requireArray(_ value: JSONValue?, apiKey: String, label: String) throws -> [JSONValue] {
        if let arr = value?.arrayValue {
            return arr
        }
        let snippet = ApiKeyRedactor.createSnippet(value?.toCompactJSONString(), apiKey: apiKey)
        throw DoodStreamError.makeAPI(
            statusCode: 200,
            message: "Expected JSON array for \(label).",
            responseSnippet: snippet,
            apiKey: apiKey
        )
    }

    private static func readString(_ obj: [String: JSONValue], keys: [String]) -> String {
        for key in keys {
            if let value = obj[key], let scalar = value.scalarString {
                return scalar
            }
        }
        return ""
    }

    private static func readNullableString(_ obj: [String: JSONValue], keys: [String]) -> String? {
        for key in keys {
            if let value = obj[key], let scalar = value.scalarString, !scalar.isEmpty {
                return scalar
            }
        }
        return nil
    }

    private static func readInt64(
        _ obj: [String: JSONValue],
        apiKey: String,
        key: String,
        defaultValue: Int64 = 0
    ) throws -> Int64 {
        guard let value = obj[key], !value.isNull else {
            return defaultValue
        }
        return try parseInt64(value, apiKey: apiKey, key: key)
    }

    private static func readInt(
        _ obj: [String: JSONValue],
        apiKey: String,
        key: String,
        defaultValue: Int = 0
    ) throws -> Int {
        let value = try readInt64(obj, apiKey: apiKey, key: key, defaultValue: Int64(defaultValue))
        guard let intValue = Int(exactly: value) else {
            throw DoodStreamError.makeAPI(
                statusCode: 200,
                message: "Integer overflow for field \(key).",
                apiKey: apiKey
            )
        }
        return intValue
    }

    private static func parseInt64(_ value: JSONValue, apiKey: String, key: String) throws -> Int64 {
        switch value {
        case let .int(intValue):
            return intValue
        case let .string(text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if ApiKeyRedactor.isPureASCIISignedInt(trimmed), let parsed = Int64(trimmed) {
                return parsed
            }
            let snippet = ApiKeyRedactor.createSnippet(trimmed, apiKey: apiKey)
            throw DoodStreamError.makeAPI(
                statusCode: 200,
                message: "Expected integer for field \(key).",
                responseSnippet: snippet,
                apiKey: apiKey
            )
        case .bool:
            throw DoodStreamError.makeAPI(
                statusCode: 200,
                message: "Expected integer for field \(key), got boolean.",
                apiKey: apiKey
            )
        case .null, .number, .array, .object:
            let snippet = ApiKeyRedactor.createSnippet(value.toCompactJSONString(), apiKey: apiKey)
            throw DoodStreamError.makeAPI(
                statusCode: 200,
                message: "Expected integer for field \(key).",
                responseSnippet: snippet,
                apiKey: apiKey
            )
        }
    }

    private static func readBool(_ obj: [String: JSONValue], key: String) -> Bool {
        parseBoolValue(obj[key])
    }

    private static func parseBoolValue(_ value: JSONValue?) -> Bool {
        guard let value else { return false }
        switch value {
        case let .bool(flag):
            return flag
        case let .int(intValue):
            return intValue == 1
        case let .string(text):
            switch text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "true", "1", "yes":
                return true
            default:
                return false
            }
        case .null, .number, .array, .object:
            return false
        }
    }

    private static func firstNonEmpty(_ candidates: [String]) -> String {
        candidates.first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? ""
    }
}
