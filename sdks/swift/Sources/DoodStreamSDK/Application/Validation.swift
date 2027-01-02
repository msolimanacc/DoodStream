import Foundation

/// Pure-Swift input validators and URL helpers (zero Swift Regex literals for iOS 15 / macOS 12 compatibility).
public enum Validation {
    public static func requireNonEmpty(_ value: String?, field: String) throws -> String {
        guard let value else {
            throw DoodStreamError.makeValidation(
                field: field,
                message: "\(field) is required and cannot be empty or whitespace."
            )
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw DoodStreamError.makeValidation(
                field: field,
                message: "\(field) is required and cannot be empty or whitespace."
            )
        }
        return trimmed
    }

    public static func requirePositive(_ value: Int?, field: String) throws -> Int? {
        if let value, value < 1 {
            throw DoodStreamError.makeValidation(
                field: field,
                message: "\(field) must be >= 1."
            )
        }
        return value
    }

    public static func requireRange(_ value: Int?, min: Int, max: Int, field: String) throws -> Int? {
        if let value, value < min || value > max {
            throw DoodStreamError.makeValidation(
                field: field,
                message: "\(field) must be between \(min) and \(max)."
            )
        }
        return value
    }

    public static func requireNonEmptyList(_ values: [String], field: String) throws -> String {
        guard !values.isEmpty else {
            throw DoodStreamError.makeValidation(
                field: field,
                message: "\(field) must contain at least one value."
            )
        }
        let cleaned = try values.map { try requireNonEmpty($0, field: field) }
        return cleaned.joined(separator: ",")
    }

    public static func containsWhitespaceOrControl(_ value: String) -> Bool {
        for scalar in value.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F || scalar.properties.isWhitespace {
                return true
            }
        }
        return false
    }

    /// Parses `scheme://authority/rest` without regex literals.
    static func splitAbsoluteURL(_ value: String) -> (scheme: String, authority: String, pathAndMore: String)? {
        guard let range = value.range(of: "://") else {
            return nil
        }
        let scheme = String(value[..<range.lowerBound])
        guard isValidScheme(scheme) else {
            return nil
        }
        let afterScheme = value[range.upperBound...]
        let delimiterIndex = afterScheme.firstIndex { $0 == "/" || $0 == "?" || $0 == "#" } ?? afterScheme.endIndex
        let authority = String(afterScheme[..<delimiterIndex])
        guard !authority.isEmpty, !authority.hasPrefix(":"), !authority.hasSuffix(":") else {
            return nil
        }
        let pathAndMore = String(afterScheme[delimiterIndex...])
        return (scheme.lowercased(), authority, pathAndMore)
    }

    private static func isValidScheme(_ scheme: String) -> Bool {
        let bytes = Array(scheme.utf8)
        guard let first = bytes.first,
              (first >= 0x41 && first <= 0x5A) || (first >= 0x61 && first <= 0x7A) else {
            return false
        }
        for byte in bytes.dropFirst() {
            let valid = (byte >= 0x41 && byte <= 0x5A)
                || (byte >= 0x61 && byte <= 0x7A)
                || (byte >= 0x30 && byte <= 0x39)
                || byte == 0x2B // '+'
                || byte == 0x2D // '-'
                || byte == 0x2E // '.'
            if !valid {
                return false
            }
        }
        return true
    }

    public static func validateHttpUrl(_ value: String?, field: String) throws -> String {
        let trimmed = try requireNonEmpty(value, field: field)
        guard !containsWhitespaceOrControl(trimmed) else {
            throw DoodStreamError.makeValidation(
                field: field,
                message: "\(field) must be a valid HTTP/HTTPS URL without whitespace or control characters."
            )
        }
        guard let parts = splitAbsoluteURL(trimmed) else {
            throw DoodStreamError.makeValidation(
                field: field,
                message: "\(field) must be a valid http:// or https:// URL."
            )
        }
        guard parts.scheme == "http" || parts.scheme == "https" else {
            throw DoodStreamError.makeValidation(
                field: field,
                message: "\(field) must use the http or https scheme."
            )
        }
        return trimmed
    }

    public static func normalizeHttpBaseUrl(_ value: String?, field: String) throws -> String {
        var normalized = try validateHttpUrl(value, field: field)
        if normalized.contains("?") || normalized.contains("#") {
            throw DoodStreamError.makeValidation(
                field: field,
                message: "\(field) must not include a query string or fragment."
            )
        }
        while normalized.hasSuffix("/") {
            normalized.removeLast()
        }
        return normalized
    }

    public static func validateDateOnly(_ value: String?, field: String) throws -> String? {
        guard let value else { return nil }
        let trimmed = try requireNonEmpty(value, field: field)
        let bytes = Array(trimmed.utf8)
        guard bytes.count == 10,
              bytes[4] == 0x2D, bytes[7] == 0x2D,
              let year = parseFixedDigits(bytes, start: 0, length: 4),
              let month = parseFixedDigits(bytes, start: 5, length: 2),
              let day = parseFixedDigits(bytes, start: 8, length: 2) else {
            throw DoodStreamError.makeValidation(
                field: field,
                message: "\(field) must match YYYY-MM-DD."
            )
        }
        guard ApiKeyRedactor.isValidCalendarDateTime(year: year, month: month, day: day, hour: 0, minute: 0, second: 0) else {
            throw DoodStreamError.makeValidation(
                field: field,
                message: "\(field) is not a valid calendar date: \(trimmed)"
            )
        }
        return trimmed
    }

    /// Validates `created` filter as either a non-negative ASCII integer (minutes ago)
    /// or a strict Gregorian calendar timestamp `"YYYY-MM-DD HH:MM:SS"`.
    public static func validateCreatedFilter(_ value: String?, field: String = "created") throws -> String? {
        guard let value else { return nil }
        let trimmed = try requireNonEmpty(value, field: field)
        if ApiKeyRedactor.isPureASCIIDigits(trimmed) {
            return trimmed
        }
        let bytes = Array(trimmed.utf8)
        guard bytes.count == 19,
              bytes[4] == 0x2D, bytes[7] == 0x2D,
              bytes[10] == 0x20,
              bytes[13] == 0x3A, bytes[16] == 0x3A,
              let year = parseFixedDigits(bytes, start: 0, length: 4),
              let month = parseFixedDigits(bytes, start: 5, length: 2),
              let day = parseFixedDigits(bytes, start: 8, length: 2),
              let hour = parseFixedDigits(bytes, start: 11, length: 2),
              let minute = parseFixedDigits(bytes, start: 14, length: 2),
              let second = parseFixedDigits(bytes, start: 17, length: 2) else {
            throw DoodStreamError.makeValidation(
                field: field,
                message: "\(field) must be a non-negative integer (minutes ago) or strict YYYY-MM-DD HH:MM:SS timestamp."
            )
        }
        guard ApiKeyRedactor.isValidCalendarDateTime(year: year, month: month, day: day, hour: hour, minute: minute, second: second) else {
            throw DoodStreamError.makeValidation(
                field: field,
                message: "\(field) is not a valid calendar date/time: \(trimmed)"
            )
        }
        return trimmed
    }

    public static func encodePathSegment(_ segment: String) -> String {
        DoodStreamError.percentEncodeComponent(segment)
    }

    public static func encodeQueryValue(_ value: String) -> String {
        DoodStreamError.percentEncodeComponent(value)
    }

    private static func parseFixedDigits(_ bytes: [UInt8], start: Int, length: Int) -> Int? {
        var result = 0
        for i in start..<(start + length) {
            let b = bytes[i]
            guard b >= 0x30 && b <= 0x39 else {
                return nil
            }
            result = result * 10 + Int(b - 0x30)
        }
        return result
    }
}
