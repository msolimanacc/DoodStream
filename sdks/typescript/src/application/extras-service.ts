import { DEFAULT_EMBED_BASE_URL, normalizeHttpBaseUrl } from "../domain/config.js";
import { ValidationError } from "../domain/errors.js";
import type { EmbedUrlOptions, SubtitleTrack } from "../domain/models.js";
import { requireHttpUrl } from "./validation.js";

/**
 * Pure, zero-network URL builders for DoodStream embed extras (posters and remote subtitles).
 */
export class ExtrasService {
  private readonly embedBaseUrl: string;

  constructor(embedBaseUrl: string = DEFAULT_EMBED_BASE_URL) {
    this.embedBaseUrl = normalizeHttpBaseUrl(embedBaseUrl, "embedBaseUrl");
  }

  /**
   * Builds `{embedBaseUrl}/e/{code}?c_poster={encoded}`.
   */
  buildRemoteSplashUrl(fileCodeOrEmbedPath: string, posterUrl: string): string {
    const code = extractFileCode(fileCodeOrEmbedPath);
    requireHttpUrl(posterUrl, "posterUrl");
    return `${this.embedBaseUrl}/e/${encodeURIComponent(code)}?c_poster=${encodeURIComponent(posterUrl)}`;
  }

  /**
   * Builds `{embedBaseUrl}/e/{code}?c1_file={encoded}&c1_label={encoded}&c2_file=...`.
   */
  buildRemoteSubtitlesUrl(
    fileCodeOrEmbedPath: string,
    subtitles: readonly SubtitleTrack[],
  ): string {
    const code = extractFileCode(fileCodeOrEmbedPath);
    const query = buildSubtitlesQuery(subtitles);
    return `${this.embedBaseUrl}/e/${encodeURIComponent(code)}?${query}`;
  }

  /**
   * Builds `{embedBaseUrl}/e/{code}?subtitle_json={encoded}`.
   */
  buildRemoteSubtitleJsonUrl(fileCodeOrEmbedPath: string, subtitleJsonUrl: string): string {
    const code = extractFileCode(fileCodeOrEmbedPath);
    requireHttpUrl(subtitleJsonUrl, "subtitleJsonUrl");
    return `${this.embedBaseUrl}/e/${encodeURIComponent(code)}?subtitle_json=${encodeURIComponent(subtitleJsonUrl)}`;
  }

  /**
   * Composes an embed URL combining optional `posterUrl` with either `subtitles` OR `subtitleJsonUrl`.
   * Throws `ValidationError` if both `subtitles` and `subtitleJsonUrl` are supplied simultaneously.
   */
  buildEmbedUrl(fileCodeOrEmbedPath: string, options: EmbedUrlOptions): string {
    const code = extractFileCode(fileCodeOrEmbedPath);
    if (!options || typeof options !== "object") {
      throw new ValidationError("options is required.");
    }
    if (options.subtitles !== undefined && options.subtitleJsonUrl !== undefined) {
      throw new ValidationError(
        "subtitles and subtitleJsonUrl cannot both be specified at the same time.",
      );
    }

    const parts: string[] = [];
    if (options.posterUrl !== undefined) {
      requireHttpUrl(options.posterUrl, "posterUrl");
      parts.push(`c_poster=${encodeURIComponent(options.posterUrl)}`);
    }
    if (options.subtitles !== undefined) {
      parts.push(buildSubtitlesQuery(options.subtitles));
    } else if (options.subtitleJsonUrl !== undefined) {
      requireHttpUrl(options.subtitleJsonUrl, "subtitleJsonUrl");
      parts.push(`subtitle_json=${encodeURIComponent(options.subtitleJsonUrl)}`);
    }

    const baseEmbed = `${this.embedBaseUrl}/e/${encodeURIComponent(code)}`;
    return parts.length === 0 ? baseEmbed : `${baseEmbed}?${parts.join("&")}`;
  }
}

function extractFileCode(input: string): string {
  if (typeof input !== "string" || input.trim().length === 0) {
    throw new ValidationError("fileCodeOrEmbedPath is required and cannot be empty or whitespace.");
  }

  let trimmed = input.trim();
  if (trimmed.startsWith("//")) {
    trimmed = `https:${trimmed}`;
  }

  let pathPart: string;
  let isAbsoluteHttp = false;
  try {
    const parsed = new URL(trimmed);
    if (parsed.protocol === "http:" || parsed.protocol === "https:") {
      pathPart = parsed.pathname;
      isAbsoluteHttp = true;
    } else {
      pathPart = trimmed;
    }
  } catch {
    pathPart = trimmed;
  }

  if (!isAbsoluteHttp) {
    const queryIdx = pathPart.search(/[?#]/);
    if (queryIdx >= 0) {
      pathPart = pathPart.slice(0, queryIdx);
    }
  }

  const rawPath = pathPart.trim();
  let normalized = rawPath.replace(/^\/+/, "");
  if (normalized.toLowerCase().startsWith("e/")) {
    normalized = normalized.slice(2);
  } else if ((rawPath.startsWith("/") || isAbsoluteHttp) && normalized.toLowerCase() === "e") {
    throw new ValidationError("Could not extract a valid file code from fileCodeOrEmbedPath.");
  }
  normalized = normalized.replace(/\/+$/, "");

  if (!normalized || normalized.includes("/") || /\s/.test(normalized)) {
    throw new ValidationError("Could not extract a valid file code from fileCodeOrEmbedPath.");
  }

  return normalized;
}

function buildSubtitlesQuery(subtitles: readonly SubtitleTrack[]): string {
  if (!Array.isArray(subtitles) || subtitles.length === 0) {
    throw new ValidationError("At least one subtitle track is required.");
  }

  const parts: string[] = [];
  for (let i = 0; i < subtitles.length; i++) {
    const track = subtitles[i];
    if (!track || typeof track !== "object") {
      throw new ValidationError(`Subtitle track at index ${i} cannot be null or undefined.`);
    }
    requireHttpUrl(track.fileUrl, `subtitles[${i}].fileUrl`);
    if (typeof track.label !== "string" || track.label.trim().length === 0) {
      throw new ValidationError(`subtitles[${i}].label is required and cannot be empty or whitespace.`);
    }
    const index = i + 1;
    parts.push(`c${index}_file=${encodeURIComponent(track.fileUrl)}`);
    parts.push(`c${index}_label=${encodeURIComponent(track.label)}`);
  }

  return parts.join("&");
}
