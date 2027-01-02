import Foundation

/// Pure-Swift utility for API-key redaction, snippet truncation, RFC 7578 multipart escaping,
/// Gregorian calendar validation, and HTTP `Retry-After` parsing.
public enum ApiKeyRedactor {
    public static let redactedValue = DoodStreamError.redactedMarker
    public static let defaultSnippetMaxLength = 300
    public static let defaultMaxRetryAfter: TimeInterval = 3600.0

    private static let monthMap: [String: Int] = [
        "Jan": 1, "Feb": 2, "Mar": 3, "Apr": 4,
        "May": 5, "Jun": 6, "Jul": 7, "Aug": 8,
        "Sep": 9, "Oct": 10, "Nov": 11, "Dec": 12
    ]

    private static let weekdaySet: Set<String> = [
        "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"
    ]

    public static func redact(_ input: String?, apiKey: String? = nil) -> String {
        DoodStreamError.redact(input, apiKey: apiKey)
    }

    /// Redacts sensitive key material FIRST, collapses whitespace, then truncates to `maxLength`.
    public static func createSnippet(
        _ body: String?,
        apiKey: String? = nil,
        maxLength: Int = defaultSnippetMaxLength
    ) -> String {
        guard let body, !body.isEmpty else {
            return ""
        }
        let limit = maxLength > 0 ? maxLength : defaultSnippetMaxLength
        let redacted = collapseWhitespace(redact(body, apiKey: apiKey))
        guard !redacted.isEmpty else {
            return ""
        }
        if redacted.count <= limit {
            return redacted
        }
        let endIndex = redacted.index(redacted.startIndex, offsetBy: limit)
        return String(redacted[..<endIndex]) + "..."
    }

    /// Strips ASCII control characters (`0x00...0x1F`, `0x7F`, including CR/LF) and escapes
    /// `\` BEFORE `"` for RFC 7578 `Content-Disposition` filenames.
    public static func escapeMultipartFilename(_ fileName: String?) -> String {
        guard let fileName, !fileName.isEmpty else {
            return "upload.bin"
        }
        let cleaned = stripControlChars(fileName)
        guard !cleaned.isEmpty else {
            return "upload.bin"
        }
        return cleaned
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    /// Strips ASCII control characters (`0x00...0x1F`, `0x7F`, including CR/LF) from MIME headers.
    public static func sanitizeHeaderValue(_ value: String?, fallback: String) -> String {
        guard let value, !value.isEmpty else {
            return fallback
        }
        let cleaned = stripControlChars(value).trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? fallback : cleaned
    }

    /// Strips CR and LF characters from multipart form field values.
    public static func stripCrLf(_ value: String?) -> String {
        guard let value, !value.isEmpty else {
            return ""
        }
        return value
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
    }

    /// Strips all ASCII control characters (`0x00...0x1F` and `0x7F`).
    public static func stripControlChars(_ value: String) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.reserveCapacity(value.unicodeScalars.count)
        for scalar in value.unicodeScalars {
            if scalar.value >= 0x20 && scalar.value != 0x7F {
                scalars.append(scalar)
            }
        }
        return String(scalars)
    }

    /// Parses HTTP `Retry-After` as pure ASCII delta-seconds or IMF-fixdate (RFC 1123 GMT/UTC).
    ///
    /// Guards against `NaN`, `Inf`/`Infinity`, `-Inf`/`-Infinity`, negative values, non-ASCII digits,
    /// and overflow. Negative values clamp to `0`; values above `maxRetryAfter` clamp to `maxRetryAfter`.
    public static func parseRetryAfter(
        _ headerValue: String?,
        nowEpochMillis: Int64,
        maxRetryAfter: TimeInterval = defaultMaxRetryAfter
    ) -> TimeInterval? {
        guard let headerValue else {
            return nil
        }
        let trimmed = headerValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }
        let cap = (maxRetryAfter.isFinite && maxRetryAfter >= 0) ? maxRetryAfter : 0.0

        if isPureASCIINumber(trimmed) {
            guard let seconds = Double(trimmed), seconds.isFinite else {
                return trimmed.hasPrefix("-") ? 0.0 : cap
            }
            if seconds <= 0.0 {
                return 0.0
            }
            if seconds >= cap {
                return cap
            }
            return seconds
        }

        if let targetMillis = parseIMFFixdateMillis(trimmed) {
            let deltaMillis = targetMillis - nowEpochMillis
            if deltaMillis <= 0 {
                return 0.0
            }
            let deltaSeconds = Double(deltaMillis) / 1000.0
            if !deltaSeconds.isFinite || deltaSeconds >= cap {
                return cap
            }
            return deltaSeconds
        }

        return nil
    }

    public static func capRetryAfter(_ retryAfter: TimeInterval?, maxRetryAfter: TimeInterval) -> TimeInterval? {
        guard let retryAfter else {
            return nil
        }
        let cap = (maxRetryAfter.isFinite && maxRetryAfter >= 0) ? maxRetryAfter : 0.0
        if retryAfter.isNaN {
            return nil
        }
        if retryAfter <= 0 {
            return 0.0
        }
        if !retryAfter.isFinite || retryAfter > cap {
            return cap
        }
        return retryAfter
    }

    static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
    }

    static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 1, 3, 5, 7, 8, 10, 12:
            return 31
        case 4, 6, 9, 11:
            return 30
        case 2:
            return isLeapYear(year) ? 29 : 28
        default:
            return 0
        }
    }

    static func isValidCalendarDateTime(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        second: Int
    ) -> Bool {
        guard year >= 1, (1...12).contains(month) else {
            return false
        }
        let maxDay = daysInMonth(year: year, month: month)
        guard (1...maxDay).contains(day) else {
            return false
        }
        return (0...23).contains(hour) && (0...59).contains(minute) && (0...59).contains(second)
    }

    static func isPureASCIIDigits(_ value: String) -> Bool {
        guard !value.isEmpty else {
            return false
        }
        for byte in value.utf8 {
            if byte < 0x30 || byte > 0x39 {
                return false
            }
        }
        return true
    }

    static func isPureASCIISignedInt(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        guard !bytes.isEmpty else {
            return false
        }
        var start = 0
        if bytes[0] == 0x2B || bytes[0] == 0x2D { // '+' or '-'
            start = 1
        }
        guard start < bytes.count else {
            return false
        }
        for i in start..<bytes.count {
            if bytes[i] < 0x30 || bytes[i] > 0x39 {
                return false
            }
        }
        return true
    }

    // Pure ASCII matcher for `[+-]?(\d+(\.\d*)?|\.\d+)([eE][+-]?\d+)?`
    private static func isPureASCIINumber(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        var i = 0
        if i < bytes.count && (bytes[i] == 0x2B || bytes[i] == 0x2D) {
            i += 1
        }
        var intDigits = 0
        while i < bytes.count && bytes[i] >= 0x30 && bytes[i] <= 0x39 {
            intDigits += 1
            i += 1
        }
        var fracDigits = 0
        if i < bytes.count && bytes[i] == 0x2E { // '.'
            i += 1
            while i < bytes.count && bytes[i] >= 0x30 && bytes[i] <= 0x39 {
                fracDigits += 1
                i += 1
            }
        }
        if intDigits == 0 && fracDigits == 0 {
            return false
        }
        if i < bytes.count && (bytes[i] == 0x65 || bytes[i] == 0x45) { // 'e' or 'E'
            i += 1
            if i < bytes.count && (bytes[i] == 0x2B || bytes[i] == 0x2D) {
                i += 1
            }
            var expDigits = 0
            while i < bytes.count && bytes[i] >= 0x30 && bytes[i] <= 0x39 {
                expDigits += 1
                i += 1
            }
            if expDigits == 0 {
                return false
            }
        }
        return i == bytes.count
    }

    // Parses IMF-fixdate: `Wed, 21 Oct 2015 07:28:00 GMT` (also accepting `UTC`).
    private static func parseIMFFixdateMillis(_ value: String) -> Int64? {
        guard let commaIndex = value.firstIndex(of: ",") else {
            return nil
        }
        let weekday = String(value[..<commaIndex])
        guard weekdaySet.contains(weekday) else {
            return nil
        }
        let afterComma = value[value.index(after: commaIndex)...]
            .trimmingCharacters(in: .whitespaces)
        let parts = afterComma.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count == 5 else {
            return nil
        }
        let dayStr = String(parts[0])
        let monthStr = String(parts[1])
        let yearStr = String(parts[2])
        let timeStr = String(parts[3])
        let tzStr = String(parts[4])

        guard tzStr == "GMT" || tzStr == "UTC",
              isPureASCIIDigits(dayStr), (1...2).contains(dayStr.count),
              let day = Int(dayStr),
              let month = monthMap[monthStr],
              isPureASCIIDigits(yearStr), yearStr.count == 4,
              let year = Int(yearStr) else {
            return nil
        }

        let timeParts = timeStr.split(separator: ":", omittingEmptySubsequences: false)
        guard timeParts.count == 3 else {
            return nil
        }
        let hStr = String(timeParts[0])
        let mStr = String(timeParts[1])
        let sStr = String(timeParts[2])
        guard hStr.count == 2, mStr.count == 2, sStr.count == 2,
              isPureASCIIDigits(hStr), isPureASCIIDigits(mStr), isPureASCIIDigits(sStr),
              let hour = Int(hStr), let minute = Int(mStr), let second = Int(sStr) else {
            return nil
        }

        guard isValidCalendarDateTime(year: year, month: month, day: day, hour: hour, minute: minute, second: second) else {
            return nil
        }
        return civilToEpochMillis(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
    }

    // Howard Hinnant's civil-to-days algorithm (UTC, pure integer arithmetic).
    private static func civilToEpochMillis(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        second: Int
    ) -> Int64 {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        let days = Int64(era) * 146_097 + Int64(doe) - 719_468
        let epochSeconds = days * 86_400 + Int64(hour) * 3_600 + Int64(minute) * 60 + Int64(second)
        return epochSeconds * 1_000
    }

    private static func collapseWhitespace(_ input: String) -> String {
        var result = ""
        result.reserveCapacity(input.count)
        var lastWasSpace = false
        var started = false
        for char in input {
            if char.isWhitespace || char.isNewline {
                if started && !lastWasSpace {
                    result.append(" ")
                    lastWasSpace = true
                }
            } else {
                result.append(char)
                started = true
                lastWasSpace = false
            }
        }
        if result.hasSuffix(" ") {
            result.removeLast()
        }
        return result
    }
}
