use url::form_urlencoded;
use url::Url;

use crate::domain::config::DEFAULT_EMBED_BASE_URL;
use crate::domain::errors::DoodStreamError;
use crate::domain::models::{EmbedUrlOptions, SubtitleTrack};

use super::{require_non_empty, validate_http_url};

/// Pure, zero-network helper service for constructing DoodStream embed URLs.
#[derive(Debug, Clone)]
pub struct ExtrasService {
    embed_base_url: String,
}

impl ExtrasService {
    pub fn new(embed_base_url: impl Into<String>) -> Self {
        let raw = embed_base_url.into();
        let trimmed = raw.trim().trim_end_matches('/');
        let base = if trimmed.is_empty() {
            DEFAULT_EMBED_BASE_URL.to_string()
        } else {
            trimmed.to_string()
        };
        Self {
            embed_base_url: base,
        }
    }

    /// Extracts and validates a bare file code from a bare code, `/e/{code}`,
    /// protocol-relative `//host/e/{code}`, or full mirror URL.
    pub fn extract_file_code(&self, file_code_or_embed_path: &str) -> Result<String, DoodStreamError> {
        let trimmed = file_code_or_embed_path.trim();
        if trimmed.is_empty() {
            return Err(DoodStreamError::Validation {
                param: "file_code_or_embed_path".to_string(),
                message: "file code or embed path must not be empty".to_string(),
            });
        }
        if trimmed.chars().any(char::is_whitespace) {
            return Err(DoodStreamError::Validation {
                param: "file_code_or_embed_path".to_string(),
                message: "file code or embed URL must not contain whitespace".to_string(),
            });
        }

        let lower = trimmed.to_ascii_lowercase();
        let candidate = if lower.starts_with("http://")
            || lower.starts_with("https://")
            || trimmed.starts_with("//")
        {
            let to_parse = if trimmed.starts_with("//") {
                format!("https:{trimmed}")
            } else {
                trimmed.to_string()
            };
            let parsed = Url::parse(&to_parse).map_err(|_| DoodStreamError::Validation {
                param: "file_code_or_embed_path".to_string(),
                message: "invalid embed URL".to_string(),
            })?;
            if parsed.host_str().is_none() {
                return Err(DoodStreamError::Validation {
                    param: "file_code_or_embed_path".to_string(),
                    message: "invalid embed URL".to_string(),
                });
            }
            let path = parsed.path();
            match path.strip_prefix("/e/") {
                Some(code) => code.to_string(),
                None => {
                    return Err(DoodStreamError::Validation {
                        param: "file_code_or_embed_path".to_string(),
                        message: "embed URL path must start with /e/".to_string(),
                    });
                }
            }
        } else if let Some(code) = trimmed.strip_prefix("/e/") {
            code.to_string()
        } else if trimmed.starts_with('/') {
            return Err(DoodStreamError::Validation {
                param: "file_code_or_embed_path".to_string(),
                message: "relative embed path must start with /e/".to_string(),
            });
        } else {
            trimmed.to_string()
        };

        if candidate.is_empty()
            || candidate.contains('/')
            || candidate.contains('?')
            || candidate.contains('#')
        {
            return Err(DoodStreamError::Validation {
                param: "file_code_or_embed_path".to_string(),
                message: "could not extract a valid file code without extra path segments"
                    .to_string(),
            });
        }
        if candidate.chars().any(char::is_whitespace) {
            return Err(DoodStreamError::Validation {
                param: "file_code_or_embed_path".to_string(),
                message: "file code must not contain whitespace".to_string(),
            });
        }
        Ok(candidate)
    }

    /// Builds `{embed_base_url}/e/{code}?c_poster={encoded}`.
    pub fn build_remote_splash_url(
        &self,
        file_code_or_embed_path: &str,
        poster_url: &str,
    ) -> Result<String, DoodStreamError> {
        let code = self.extract_file_code(file_code_or_embed_path)?;
        let clean_poster = validate_http_url(poster_url, "poster_url")?;
        let escaped_code = encode_path_segment(&code);
        let encoded_poster = query_escape(&clean_poster);
        Ok(format!(
            "{}/e/{escaped_code}?c_poster={encoded_poster}",
            self.embed_base_url
        ))
    }

    /// Builds `{embed_base_url}/e/{code}?c1_file=...&c1_label=...`.
    pub fn build_remote_subtitles_url(
        &self,
        file_code_or_embed_path: &str,
        subtitles: &[SubtitleTrack],
    ) -> Result<String, DoodStreamError> {
        let code = self.extract_file_code(file_code_or_embed_path)?;
        if subtitles.is_empty() {
            return Err(DoodStreamError::Validation {
                param: "subtitles".to_string(),
                message: "at least one subtitle track is required".to_string(),
            });
        }
        let params = build_subtitle_params(subtitles)?;
        let escaped_code = encode_path_segment(&code);
        Ok(format!(
            "{}/e/{escaped_code}?{}",
            self.embed_base_url,
            params.join("&")
        ))
    }

    /// Builds `{embed_base_url}/e/{code}?subtitle_json={encoded}`.
    pub fn build_remote_subtitle_json_url(
        &self,
        file_code_or_embed_path: &str,
        subtitle_json_url: &str,
    ) -> Result<String, DoodStreamError> {
        let code = self.extract_file_code(file_code_or_embed_path)?;
        let clean_json = validate_http_url(subtitle_json_url, "subtitle_json_url")?;
        let escaped_code = encode_path_segment(&code);
        Ok(format!(
            "{}/e/{escaped_code}?subtitle_json={}",
            self.embed_base_url,
            query_escape(&clean_json)
        ))
    }

    /// Composes an embed URL with optional poster and either `subtitles` OR `subtitle_json_url`.
    pub fn build_embed_url(
        &self,
        file_code_or_embed_path: &str,
        opts: &EmbedUrlOptions,
    ) -> Result<String, DoodStreamError> {
        let code = self.extract_file_code(file_code_or_embed_path)?;
        let has_subs = !opts.subtitles.is_empty();
        let has_json = opts
            .subtitle_json_url
            .as_deref()
            .is_some_and(|s| !s.trim().is_empty());
        if has_subs && has_json {
            return Err(DoodStreamError::Validation {
                param: "options".to_string(),
                message: "subtitles and subtitle_json_url cannot both be specified".to_string(),
            });
        }

        let mut params = Vec::new();
        if let Some(poster) = opts.poster_url.as_deref() {
            if !poster.trim().is_empty() {
                let clean_poster = validate_http_url(poster, "poster_url")?;
                params.push(format!("c_poster={}", query_escape(&clean_poster)));
            }
        }
        if has_subs {
            params.extend(build_subtitle_params(&opts.subtitles)?);
        }
        if has_json {
            if let Some(json_url) = opts.subtitle_json_url.as_deref() {
                let clean_json = validate_http_url(json_url, "subtitle_json_url")?;
                params.push(format!("subtitle_json={}", query_escape(&clean_json)));
            }
        }

        let base = format!("{}/e/{}", self.embed_base_url, encode_path_segment(&code));
        if params.is_empty() {
            Ok(base)
        } else {
            Ok(format!("{base}?{}", params.join("&")))
        }
    }
}

fn build_subtitle_params(subtitles: &[SubtitleTrack]) -> Result<Vec<String>, DoodStreamError> {
    let mut params = Vec::with_capacity(subtitles.len() * 2);
    for (i, track) in subtitles.iter().enumerate() {
        let idx = i + 1;
        let clean_url = validate_http_url(&track.file_url, &format!("subtitles[{i}].file_url"))?;
        let clean_label = require_non_empty(&track.label, &format!("subtitles[{i}].label"))?;
        params.push(format!("c{idx}_file={}", query_escape(&clean_url)));
        params.push(format!("c{idx}_label={}", query_escape(&clean_label)));
    }
    Ok(params)
}

fn query_escape(s: &str) -> String {
    form_urlencoded::byte_serialize(s.as_bytes()).collect()
}

/// Percent-encodes a single URL path segment per RFC 3986 unreserved characters.
fn encode_path_segment(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for &b in s.as_bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'.' | b'_' | b'~') {
            out.push(b as char);
        } else {
            out.push('%');
            out.push(HEX_UPPER[(b >> 4) as usize]);
            out.push(HEX_UPPER[(b & 0x0f) as usize]);
        }
    }
    out
}

const HEX_UPPER: [char; 16] = [
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'A', 'B', 'C', 'D', 'E', 'F',
];
