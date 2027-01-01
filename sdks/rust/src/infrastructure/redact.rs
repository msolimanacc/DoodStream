use url::form_urlencoded;

pub const REDACTED_PLACEHOLDER: &str = "[REDACTED]";
pub const DEFAULT_SNIPPET_MAX_LEN: usize = 300;

/// Redacts API keys from arbitrary text across:
/// 1. Exact key occurrences (raw and form-urlencoded),
/// 2. JSON `"api_key"` / `"key"` string values (preserving closing quote),
/// 3. Query/form `api_key=...` / `key=...` pairs,
/// 4. Bare `?{api_key}` segments (preserving trailing `&` or delimiter).
pub fn redact_api_key(input: &str, api_key: &str) -> String {
    if input.is_empty() {
        return String::new();
    }
    let mut out = input.to_string();
    if !api_key.is_empty() {
        out = out.replace(api_key, REDACTED_PLACEHOLDER);
        let encoded: String = form_urlencoded::byte_serialize(api_key.as_bytes()).collect();
        if encoded != api_key {
            out = out.replace(&encoded, REDACTED_PLACEHOLDER);
        }
        let encoded_20 = encoded.replace('+', "%20");
        if encoded_20 != encoded && encoded_20 != api_key {
            out = out.replace(&encoded_20, REDACTED_PLACEHOLDER);
        }
    }
    out = redact_json_keys(&out);
    out = redact_form_keys(&out);
    out = redact_bare_query_token(&out);
    out
}

/// Redacts secrets BEFORE trimming and truncating to `max_len` Unicode scalar values.
pub fn create_snippet(body: &[u8], api_key: &str, max_len: usize) -> String {
    if body.is_empty() {
        return String::new();
    }
    let limit = if max_len == 0 {
        DEFAULT_SNIPPET_MAX_LEN
    } else {
        max_len
    };
    let text = String::from_utf8_lossy(body);
    let redacted = redact_api_key(&text, api_key);
    let trimmed = redacted.trim();
    if trimmed.is_empty() {
        return String::new();
    }
    let mut chars = trimmed.chars();
    let prefix: String = chars.by_ref().take(limit).collect();
    if chars.next().is_some() {
        format!("{prefix}...")
    } else {
        prefix
    }
}

/// Replaces JSON `"api_key": "..."` / `"key": "..."` values (case-insensitive key)
/// while preserving surrounding formatting and the closing quote.
fn redact_json_keys(input: &str) -> String {
    let bytes = input.as_bytes();
    let mut out = String::with_capacity(input.len());
    let mut i = 0;

    while i < bytes.len() {
        if let Some(matched_key_end) = match_json_secret_key(bytes, i) {
            let mut j = matched_key_end;
            while j < bytes.len() && bytes[j].is_ascii_whitespace() {
                j += 1;
            }
            if j < bytes.len() && bytes[j] == b':' {
                j += 1;
                while j < bytes.len() && bytes[j].is_ascii_whitespace() {
                    j += 1;
                }
                if j < bytes.len() && bytes[j] == b'"' {
                    j += 1;
                    // Copy `"key": "` verbatim up to value start.
                    out.push_str(&input[i..j]);
                    out.push_str(REDACTED_PLACEHOLDER);
                    // Skip JSON string contents respecting backslash escapes.
                    while j < bytes.len() {
                        if bytes[j] == b'\\' && j + 1 < bytes.len() {
                            j += 2;
                            continue;
                        }
                        if bytes[j] == b'"' {
                            out.push('"');
                            j += 1;
                            break;
                        }
                        j += 1;
                    }
                    i = j;
                    continue;
                }
            }
        }
        let ch = input[i..].chars().next().unwrap();
        out.push(ch);
        i += ch.len_utf8();
    }
    out
}

fn match_json_secret_key(bytes: &[u8], start: usize) -> Option<usize> {
    let rest = &bytes[start..];
    if rest.len() >= 9
        && rest[0] == b'"'
        && rest[8] == b'"'
        && rest[1..8].eq_ignore_ascii_case(b"api_key")
    {
        return Some(start + 9);
    }
    if rest.len() >= 5
        && rest[0] == b'"'
        && rest[4] == b'"'
        && rest[1..4].eq_ignore_ascii_case(b"key")
    {
        return Some(start + 5);
    }
    None
}

/// Replaces `(^|[\s,;&?])(api_key|key)=<value>` preserving prefix and delimiter.
fn redact_form_keys(input: &str) -> String {
    let bytes = input.as_bytes();
    let mut out = String::with_capacity(input.len());
    let mut i = 0;

    while i < bytes.len() {
        let valid_boundary = i == 0
            || matches!(
                bytes[i - 1],
                b' ' | b'\t' | b'\r' | b'\n' | b',' | b';' | b'&' | b'?'
            );
        if valid_boundary {
            if let Some(after_eq) = match_form_secret_key(bytes, i) {
                out.push_str(&input[i..after_eq]);
                out.push_str(REDACTED_PLACEHOLDER);
                let mut j = after_eq;
                while j < bytes.len()
                    && !matches!(
                        bytes[j],
                        b'&' | b' ' | b'\t' | b'\r' | b'\n' | b'"' | b'\'' | b'#' | b','
                    )
                {
                    j += 1;
                }
                i = j;
                continue;
            }
        }
        let ch = input[i..].chars().next().unwrap();
        out.push(ch);
        i += ch.len_utf8();
    }
    out
}

fn match_form_secret_key(bytes: &[u8], start: usize) -> Option<usize> {
    let rest = &bytes[start..];
    if rest.len() >= 8 && rest[..7].eq_ignore_ascii_case(b"api_key") && rest[7] == b'=' {
        return Some(start + 8);
    }
    if rest.len() >= 4 && rest[..3].eq_ignore_ascii_case(b"key") && rest[3] == b'=' {
        return Some(start + 4);
    }
    None
}

/// Replaces bare `?{api_key}` tokens (no `=` before delimiter), preserving `?` and `&`/delimiter.
fn redact_bare_query_token(input: &str) -> String {
    let bytes = input.as_bytes();
    let mut out = String::with_capacity(input.len());
    let mut i = 0;

    while i < bytes.len() {
        if bytes[i] == b'?' {
            let mut j = i + 1;
            let mut saw_equals = false;
            while j < bytes.len()
                && !matches!(
                    bytes[j],
                    b'&' | b' ' | b'\t' | b'\r' | b'\n' | b'"' | b'\'' | b'#'
                )
            {
                if bytes[j] == b'=' {
                    saw_equals = true;
                    break;
                }
                j += 1;
            }
            if !saw_equals && j > i + 1 {
                out.push('?');
                out.push_str(REDACTED_PLACEHOLDER);
                i = j;
                continue;
            }
        }
        let ch = input[i..].chars().next().unwrap();
        out.push(ch);
        i += ch.len_utf8();
    }
    out
}

/// Strips ASCII control characters (including CR/LF) without backslash/quote escaping.
///
/// Use this before passing filenames to `reqwest::multipart::Part::file_name`, which
/// already escapes `\` and `"` on the wire.
pub fn strip_control_chars(name: &str) -> String {
    name.chars().filter(|c| !c.is_ascii_control()).collect()
}

/// Sanitizes multipart filename by stripping control characters (including CR/LF),
/// escaping `\` before `"`, and ensuring header safety for raw multipart writers.
pub fn escape_multipart_filename(name: &str) -> String {
    let mut out = String::with_capacity(name.len());
    for ch in name.chars() {
        if ch.is_ascii_control() {
            continue;
        }
        match ch {
            '\\' => out.push_str("\\\\"),
            '"' => out.push_str("\\\""),
            other => out.push(other),
        }
    }
    out
}

/// Strips ASCII control characters (CR, LF, NUL, etc.) from multipart Content-Type values.
pub fn sanitize_content_type(ct: &str) -> String {
    ct.chars()
        .filter(|c| !c.is_ascii_control())
        .collect::<String>()
        .trim()
        .to_string()
}

/// Strips CR and LF characters from multipart text form values.
pub fn sanitize_form_value(val: &str) -> String {
    val.chars().filter(|&c| c != '\r' && c != '\n').collect()
}
