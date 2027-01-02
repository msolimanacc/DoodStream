import Foundation

/// Pure, zero-network URL builders for DoodStream embed extras (posters and remote subtitles).
public final class ExtrasService: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let embedBaseUrl: String

    public init(embedBaseUrl: String = DoodStreamConfig.defaultEmbedBaseUrl) throws {
        self.embedBaseUrl = try Validation.normalizeHttpBaseUrl(embedBaseUrl, field: "embedBaseUrl")
    }

    /// Extracts and validates the bare file code from a code, `/e/{code}` path, or mirror embed URL.
    ///
    /// Checks internal whitespace BEFORE URI parsing, rejects `?query` / `#fragment`
    /// (even empty trailing `?`/`#`), rejects extra path segments, and rejects non-`/e/` absolute URLs.
    public func extractFileCode(_ fileCodeOrEmbedPath: String) throws -> String {
        let raw = try Validation.requireNonEmpty(fileCodeOrEmbedPath, field: "fileCodeOrEmbedPath")

        // Check internal whitespace and control chars BEFORE URI parsing.
        if Validation.containsWhitespaceOrControl(raw) {
            throw DoodStreamError.makeValidation(
                field: "fileCodeOrEmbedPath",
                message: "fileCodeOrEmbedPath must not contain whitespace or control characters."
            )
        }

        // Reject query or fragment (even empty trailing '?' or '#').
        if raw.contains("?") || raw.contains("#") {
            throw DoodStreamError.makeValidation(
                field: "fileCodeOrEmbedPath",
                message: "Embed URL or path must not include a query string or fragment."
            )
        }

        let lower = raw.lowercased()
        let code: String
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || raw.hasPrefix("//") {
            let candidate = raw.hasPrefix("//") ? "https:\(raw)" : raw
            guard let parts = Validation.splitAbsoluteURL(candidate),
                  parts.scheme == "http" || parts.scheme == "https" else {
                throw DoodStreamError.makeValidation(
                    field: "fileCodeOrEmbedPath",
                    message: "Invalid embed URL."
                )
            }
            guard parts.pathAndMore.hasPrefix("/e/") else {
                throw DoodStreamError.makeValidation(
                    field: "fileCodeOrEmbedPath",
                    message: "Embed URL path must start with /e/."
                )
            }
            code = String(parts.pathAndMore.dropFirst(3))
        } else if raw.contains("://") {
            throw DoodStreamError.makeValidation(
                field: "fileCodeOrEmbedPath",
                message: "Embed URL must use the http or https scheme."
            )
        } else if raw.hasPrefix("/e/") {
            code = String(raw.dropFirst(3))
        } else if raw.hasPrefix("/") {
            throw DoodStreamError.makeValidation(
                field: "fileCodeOrEmbedPath",
                message: "Relative embed path must start with /e/."
            )
        } else {
            code = raw
        }

        guard !code.isEmpty, !code.contains("/") else {
            throw DoodStreamError.makeValidation(
                field: "fileCodeOrEmbedPath",
                message: "Could not extract a valid file code without extra path segments."
            )
        }
        return code
    }

    /// Builds `{embedBaseUrl}/e/{code}?c_poster={encoded}`.
    public func buildRemoteSplashUrl(fileCodeOrEmbedPath: String, posterUrl: String) throws -> String {
        let code = try extractFileCode(fileCodeOrEmbedPath)
        let cleanPoster = try Validation.validateHttpUrl(posterUrl, field: "posterUrl")
        return "\(embedBaseUrl)/e/\(Validation.encodePathSegment(code))?c_poster=\(Validation.encodeQueryValue(cleanPoster))"
    }

    /// Builds `{embedBaseUrl}/e/{code}?c1_file={encoded}&c1_label={encoded}&c2_file=...`.
    public func buildRemoteSubtitlesUrl(fileCodeOrEmbedPath: String, subtitles: [SubtitleTrack]) throws -> String {
        let code = try extractFileCode(fileCodeOrEmbedPath)
        guard !subtitles.isEmpty else {
            throw DoodStreamError.makeValidation(
                field: "subtitles",
                message: "At least one subtitle track is required."
            )
        }
        let params = try buildSubtitleParams(subtitles)
        return "\(embedBaseUrl)/e/\(Validation.encodePathSegment(code))?\(params.joined(separator: "&"))"
    }

    /// Builds `{embedBaseUrl}/e/{code}?subtitle_json={encoded}`.
    public func buildRemoteSubtitleJsonUrl(fileCodeOrEmbedPath: String, subtitleJsonUrl: String) throws -> String {
        let code = try extractFileCode(fileCodeOrEmbedPath)
        let cleanJSON = try Validation.validateHttpUrl(subtitleJsonUrl, field: "subtitleJsonUrl")
        return "\(embedBaseUrl)/e/\(Validation.encodePathSegment(code))?subtitle_json=\(Validation.encodeQueryValue(cleanJSON))"
    }

    /// Composes an embed URL combining optional `posterUrl` with either `subtitles` OR `subtitleJsonUrl`.
    ///
    /// Throws `DoodStreamError.validation` if both `subtitles` and `subtitleJsonUrl` are supplied.
    public func buildEmbedUrl(fileCodeOrEmbedPath: String, options: EmbedUrlOptions) throws -> String {
        let code = try extractFileCode(fileCodeOrEmbedPath)
        let hasSubs = !(options.subtitles ?? []).isEmpty
        let hasJSON = !(options.subtitleJsonUrl?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "").isEmpty

        if hasSubs && hasJSON {
            throw DoodStreamError.makeValidation(
                field: "options",
                message: "subtitles and subtitleJsonUrl cannot both be specified at the same time."
            )
        }

        var params: [String] = []
        if let poster = options.posterUrl, !poster.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let cleanPoster = try Validation.validateHttpUrl(poster, field: "posterUrl")
            params.append("c_poster=\(Validation.encodeQueryValue(cleanPoster))")
        }
        if hasSubs, let subtitles = options.subtitles {
            params.append(contentsOf: try buildSubtitleParams(subtitles))
        } else if hasJSON, let jsonURL = options.subtitleJsonUrl {
            let cleanJSON = try Validation.validateHttpUrl(jsonURL, field: "subtitleJsonUrl")
            params.append("subtitle_json=\(Validation.encodeQueryValue(cleanJSON))")
        }

        let base = "\(embedBaseUrl)/e/\(Validation.encodePathSegment(code))"
        return params.isEmpty ? base : "\(base)?\(params.joined(separator: "&"))"
    }

    private func buildSubtitleParams(_ subtitles: [SubtitleTrack]) throws -> [String] {
        var params: [String] = []
        params.reserveCapacity(subtitles.count * 2)
        for (index, track) in subtitles.enumerated() {
            let number = index + 1
            let cleanURL = try Validation.validateHttpUrl(track.fileUrl, field: "subtitles[\(index)].fileUrl")
            let cleanLabel = try Validation.requireNonEmpty(track.label, field: "subtitles[\(index)].label")
            params.append("c\(number)_file=\(Validation.encodeQueryValue(cleanURL))")
            params.append("c\(number)_label=\(Validation.encodeQueryValue(cleanLabel))")
        }
        return params
    }

    public var description: String { "ExtrasService(embedBaseUrl: \(embedBaseUrl))" }
    public var debugDescription: String { description }
}
