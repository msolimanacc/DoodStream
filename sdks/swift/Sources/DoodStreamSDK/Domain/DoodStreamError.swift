import Foundation

/// Errors thrown by `DoodStreamSDK`.
///
/// All error messages, API messages, and response snippets are automatically redacted
/// to prevent API-key leakage. Raw transport errors (`URLError` / `NSError`) are never
/// attached as underlying errors.
public enum DoodStreamError: Error, Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible, LocalizedError {
    /// Non-200 API/HTTP error other than authentication, not-found, or rate-limit errors.
    case api(
        statusCode: Int,
        message: String,
        apiMessage: String,
        serverTime: String?,
        responseSnippet: String
    )
    /// Authentication failure (`401`/`403` or canonical HTTP 2xx auth phrases).
    case authentication(
        statusCode: Int,
        message: String,
        apiMessage: String,
        serverTime: String?,
        responseSnippet: String
    )
    /// Resource not found (`404`).
    case notFound(
        statusCode: Int,
        message: String,
        apiMessage: String,
        serverTime: String?,
        responseSnippet: String
    )
    /// Rate limit exceeded (`429` HTTP or API-level envelope).
    case rateLimit(
        statusCode: Int,
        message: String,
        apiMessage: String,
        serverTime: String?,
        responseSnippet: String,
        retryAfter: TimeInterval?
    )
    /// Transport, connection, or timeout error (without any raw underlying error).
    case network(
        message: String,
        isTimeout: Bool
    )
    /// Invalid configuration or request parameter rejected before sending HTTP traffic.
    case validation(
        field: String,
        message: String
    )

    public static let redactedMarker = "[REDACTED]"

    // MARK: - Redacted Factory Helpers

    public static func makeAPI(
        statusCode: Int,
        message: String,
        apiMessage: String = "",
        serverTime: String? = nil,
        responseSnippet: String = "",
        apiKey: String? = nil
    ) -> DoodStreamError {
        .api(
            statusCode: statusCode,
            message: redact(message, apiKey: apiKey),
            apiMessage: redact(apiMessage, apiKey: apiKey),
            serverTime: serverTime,
            responseSnippet: redact(responseSnippet, apiKey: apiKey)
        )
    }

    public static func makeAuthentication(
        statusCode: Int = 403,
        message: String,
        apiMessage: String = "",
        serverTime: String? = nil,
        responseSnippet: String = "",
        apiKey: String? = nil
    ) -> DoodStreamError {
        .authentication(
            statusCode: statusCode,
            message: redact(message, apiKey: apiKey),
            apiMessage: redact(apiMessage, apiKey: apiKey),
            serverTime: serverTime,
            responseSnippet: redact(responseSnippet, apiKey: apiKey)
        )
    }

    public static func makeNotFound(
        statusCode: Int = 404,
        message: String,
        apiMessage: String = "",
        serverTime: String? = nil,
        responseSnippet: String = "",
        apiKey: String? = nil
    ) -> DoodStreamError {
        .notFound(
            statusCode: statusCode,
            message: redact(message, apiKey: apiKey),
            apiMessage: redact(apiMessage, apiKey: apiKey),
            serverTime: serverTime,
            responseSnippet: redact(responseSnippet, apiKey: apiKey)
        )
    }

    public static func makeRateLimit(
        statusCode: Int = 429,
        message: String,
        apiMessage: String = "",
        serverTime: String? = nil,
        responseSnippet: String = "",
        retryAfter: TimeInterval? = nil,
        apiKey: String? = nil
    ) -> DoodStreamError {
        .rateLimit(
            statusCode: statusCode,
            message: redact(message, apiKey: apiKey),
            apiMessage: redact(apiMessage, apiKey: apiKey),
            serverTime: serverTime,
            responseSnippet: redact(responseSnippet, apiKey: apiKey),
            retryAfter: retryAfter
        )
    }

    public static func makeNetwork(
        message: String,
        isTimeout: Bool = false,
        apiKey: String? = nil
    ) -> DoodStreamError {
        .network(
            message: redact(message, apiKey: apiKey),
            isTimeout: isTimeout
        )
    }

    public static func makeValidation(
        field: String,
        message: String,
        apiKey: String? = nil
    ) -> DoodStreamError {
        .validation(
            field: field,
            message: redact(message, apiKey: apiKey)
        )
    }

    // MARK: - Convenience Properties

    public var message: String {
        switch self {
        case let .api(_, message, _, _, _),
             let .authentication(_, message, _, _, _),
             let .notFound(_, message, _, _, _),
             let .rateLimit(_, message, _, _, _, _),
             let .network(message, _),
             let .validation(_, message):
            return message
        }
    }

    public var statusCode: Int? {
        switch self {
        case let .api(statusCode, _, _, _, _),
             let .authentication(statusCode, _, _, _, _),
             let .notFound(statusCode, _, _, _, _),
             let .rateLimit(statusCode, _, _, _, _, _):
            return statusCode
        case .network, .validation:
            return nil
        }
    }

    public var apiMessage: String? {
        switch self {
        case let .api(_, _, apiMessage, _, _),
             let .authentication(_, _, apiMessage, _, _),
             let .notFound(_, _, apiMessage, _, _),
             let .rateLimit(_, _, apiMessage, _, _, _):
            return apiMessage
        case .network, .validation:
            return nil
        }
    }

    public var serverTime: String? {
        switch self {
        case let .api(_, _, _, serverTime, _),
             let .authentication(_, _, _, serverTime, _),
             let .notFound(_, _, _, serverTime, _),
             let .rateLimit(_, _, _, serverTime, _, _):
            return serverTime
        case .network, .validation:
            return nil
        }
    }

    public var responseSnippet: String? {
        switch self {
        case let .api(_, _, _, _, snippet),
             let .authentication(_, _, _, _, snippet),
             let .notFound(_, _, _, _, snippet),
             let .rateLimit(_, _, _, _, snippet, _):
            return snippet
        case .network, .validation:
            return nil
        }
    }

    public var retryAfter: TimeInterval? {
        if case let .rateLimit(_, _, _, _, _, retryAfter) = self {
            return retryAfter
        }
        return nil
    }

    public var isTimeout: Bool {
        if case let .network(_, isTimeout) = self {
            return isTimeout
        }
        return false
    }

    public var validationField: String? {
        if case let .validation(field, _) = self {
            return field
        }
        return nil
    }

    public var description: String {
        switch self {
        case let .api(statusCode, message, _, _, _):
            return "DoodStreamError.api(statusCode: \(statusCode), message: \(message))"
        case let .authentication(statusCode, message, _, _, _):
            return "DoodStreamError.authentication(statusCode: \(statusCode), message: \(message))"
        case let .notFound(statusCode, message, _, _, _):
            return "DoodStreamError.notFound(statusCode: \(statusCode), message: \(message))"
        case let .rateLimit(statusCode, message, _, _, _, retryAfter):
            if let retryAfter {
                return "DoodStreamError.rateLimit(statusCode: \(statusCode), retryAfter: \(retryAfter)s, message: \(message))"
            }
            return "DoodStreamError.rateLimit(statusCode: \(statusCode), message: \(message))"
        case let .network(message, isTimeout):
            return "DoodStreamError.network(isTimeout: \(isTimeout), message: \(message))"
        case let .validation(field, message):
            return "DoodStreamError.validation(field: \(field), message: \(message))"
        }
    }

    public var debugDescription: String {
        description
    }

    public var errorDescription: String? {
        description
    }

    // MARK: - Pure Swift Redaction & RFC 3986 Encoding

    public static func redact(_ input: String?, apiKey: String? = nil) -> String {
        guard let input, !input.isEmpty else {
            return ""
        }
        var output = input
        if let apiKey, !apiKey.isEmpty {
            output = output.replacingOccurrences(of: apiKey, with: redactedMarker)
            let encoded = percentEncodeComponent(apiKey)
            if encoded != apiKey {
                output = output.replacingOccurrences(of: encoded, with: redactedMarker)
            }
        }
        return redactPatterns(output)
    }

    /// Redacts JSON `"api_key"`/`"key"` (preserving closing quote), query/form `api_key=`/`key=`,
    /// and bare `?{api_key}` (preserving `&` delimiter and leaving `?page=1` / `?key=[REDACTED]` intact).
    public static func redactPatterns(_ input: String) -> String {
        guard !input.isEmpty else {
            return ""
        }
        var output = redactJSONKeys(in: input)
        output = redactFormKeys(in: output)
        output = redactBareQueryKey(in: output)
        return output
    }

    public static func percentEncodeComponent(_ value: String) -> String {
        let hexDigits: [UInt8] = Array("0123456789ABCDEF".utf8)
        var result: [UInt8] = []
        result.reserveCapacity(value.utf8.count)
        for byte in value.utf8 {
            if isRFC3986Unreserved(byte) {
                result.append(byte)
            } else {
                result.append(0x25) // '%'
                result.append(hexDigits[Int(byte >> 4)])
                result.append(hexDigits[Int(byte & 0x0F)])
            }
        }
        return String(decoding: result, as: UTF8.self)
    }

    private static func isRFC3986Unreserved(_ byte: UInt8) -> Bool {
        (byte >= 0x41 && byte <= 0x5A) // A-Z
            || (byte >= 0x61 && byte <= 0x7A) // a-z
            || (byte >= 0x30 && byte <= 0x39) // 0-9
            || byte == 0x2D // -
            || byte == 0x2E // .
            || byte == 0x5F // _
            || byte == 0x7E // ~
    }

    private static func isASCIIWhitespace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D || byte == 0x0B || byte == 0x0C
    }

    private static func asciiLower(_ byte: UInt8) -> UInt8 {
        if byte >= 0x41 && byte <= 0x5A {
            return byte + 32
        }
        return byte
    }

    private static func matchesASCIIInsensitive(_ bytes: [UInt8], at index: Int, literal: [UInt8]) -> Bool {
        guard index + literal.count <= bytes.count else {
            return false
        }
        for offset in 0..<literal.count {
            if asciiLower(bytes[index + offset]) != literal[offset] {
                return false
            }
        }
        return true
    }

    private static let apiKeyBytes: [UInt8] = Array("api_key".utf8)
    private static let keyBytes: [UInt8] = Array("key".utf8)
    private static let redactedBytes: [UInt8] = Array(redactedMarker.utf8)

    private static func redactJSONKeys(in input: String) -> String {
        let bytes = Array(input.utf8)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var i = 0
        while i < bytes.count {
            if bytes[i] == 0x22 { // '"'
                let keyStart = i + 1
                var matchedKeyLen = 0
                if matchesASCIIInsensitive(bytes, at: keyStart, literal: apiKeyBytes) {
                    matchedKeyLen = apiKeyBytes.count
                } else if matchesASCIIInsensitive(bytes, at: keyStart, literal: keyBytes) {
                    matchedKeyLen = keyBytes.count
                }
                if matchedKeyLen > 0, keyStart + matchedKeyLen < bytes.count, bytes[keyStart + matchedKeyLen] == 0x22 {
                    var cursor = keyStart + matchedKeyLen + 1
                    while cursor < bytes.count && isASCIIWhitespace(bytes[cursor]) {
                        cursor += 1
                    }
                    if cursor < bytes.count && bytes[cursor] == 0x3A { // ':'
                        cursor += 1
                        while cursor < bytes.count && isASCIIWhitespace(bytes[cursor]) {
                            cursor += 1
                        }
                        if cursor < bytes.count && bytes[cursor] == 0x22 { // '"'
                            let prefixEnd = cursor + 1
                            var valCursor = prefixEnd
                            var closed = false
                            while valCursor < bytes.count {
                                let b = bytes[valCursor]
                                if b == 0x5C { // '\\'
                                    valCursor += 2
                                    continue
                                }
                                if b == 0x22 { // '"'
                                    closed = true
                                    break
                                }
                                valCursor += 1
                            }
                            if closed {
                                out.append(contentsOf: bytes[i..<prefixEnd])
                                out.append(contentsOf: redactedBytes)
                                out.append(0x22) // preserve closing '"'
                                i = valCursor + 1
                                continue
                            }
                        }
                    }
                }
            }
            out.append(bytes[i])
            i += 1
        }
        return String(decoding: out, as: UTF8.self)
    }

    private static func isFormBoundaryBefore(_ byte: UInt8) -> Bool {
        isASCIIWhitespace(byte) || byte == 0x2C || byte == 0x3B || byte == 0x26 || byte == 0x3F // , ; & ?
    }

    private static func isFormValueTerminator(_ byte: UInt8) -> Bool {
        byte == 0x26 // &
            || isASCIIWhitespace(byte)
            || byte == 0x22 // "
            || byte == 0x27 // '
            || byte == 0x23 // #
            || byte == 0x2C // ,
            || byte == 0x3B // ;
    }

    private static func redactFormKeys(in input: String) -> String {
        let bytes = Array(input.utf8)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var i = 0
        while i < bytes.count {
            let atBoundary = (i == 0) || isFormBoundaryBefore(bytes[i - 1])
            if atBoundary {
                var matchedKeyLen = 0
                if matchesASCIIInsensitive(bytes, at: i, literal: apiKeyBytes) {
                    matchedKeyLen = apiKeyBytes.count
                } else if matchesASCIIInsensitive(bytes, at: i, literal: keyBytes) {
                    matchedKeyLen = keyBytes.count
                }
                if matchedKeyLen > 0, i + matchedKeyLen < bytes.count, bytes[i + matchedKeyLen] == 0x3D { // '='
                    let valueStart = i + matchedKeyLen + 1
                    out.append(contentsOf: bytes[i..<valueStart])
                    out.append(contentsOf: redactedBytes)
                    var valCursor = valueStart
                    while valCursor < bytes.count && !isFormValueTerminator(bytes[valCursor]) {
                        valCursor += 1
                    }
                    i = valCursor
                    continue
                }
            }
            out.append(bytes[i])
            i += 1
        }
        return String(decoding: out, as: UTF8.self)
    }

    private static func isBareQueryTerminator(_ byte: UInt8) -> Bool {
        byte == 0x26 // &
            || isASCIIWhitespace(byte)
            || byte == 0x22 // "
            || byte == 0x27 // '
            || byte == 0x23 // #
    }

    private static func redactBareQueryKey(in input: String) -> String {
        let bytes = Array(input.utf8)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var i = 0
        while i < bytes.count {
            if bytes[i] == 0x3F { // '?'
                var cursor = i + 1
                var sawEquals = false
                while cursor < bytes.count && !isBareQueryTerminator(bytes[cursor]) {
                    if bytes[cursor] == 0x3D { // '='
                        sawEquals = true
                        break
                    }
                    cursor += 1
                }
                if !sawEquals && cursor > i + 1 {
                    out.append(0x3F) // '?'
                    out.append(contentsOf: redactedBytes)
                    i = cursor // preserve trailing delimiter (&, whitespace, quote, #, or EOF)
                    continue
                }
            }
            out.append(bytes[i])
            i += 1
        }
        return String(decoding: out, as: UTF8.self)
    }
}
