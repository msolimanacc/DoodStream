use std::time::Duration;

use serde_json::{Map, Value};

use crate::domain::errors::DoodStreamError;
use crate::domain::models::{
    AccountInfo, AccountStat, ClonedFile, CreatedFolder, DmcaItem, FileImageItem, FileInfoItem,
    FileListItem, FileListPage, FileStatusItem, FolderContents, FolderItem,
    RemoteUploadActionResult, RemoteUploadAdded, RemoteUploadItem, RemoteUploadSlots,
    ResponseMetadata, UploadServer, UploadedFile,
};
use crate::domain::ports::HttpResponse;

use super::redact::{create_snippet, redact_api_key, DEFAULT_SNIPPET_MAX_LEN};
use super::retry_transport::parse_retry_after;

const AUTH_FAILURE_PHRASES: [&str; 3] = ["invalid key", "invalid api key", "wrong auth"];

/// Best-effort extraction of envelope `status` for retry decisions inside `RetryTransport`.
pub(crate) fn extract_envelope_status(body: &[u8]) -> Option<u16> {
    let val: Value = serde_json::from_slice(body).ok()?;
    let obj = val.as_object()?;
    parse_optional_status(obj.get("status"))
}

fn is_auth_failure_msg(msg: &str) -> bool {
    let lower = msg.to_ascii_lowercase();
    AUTH_FAILURE_PHRASES.iter().any(|p| lower.contains(p))
}

fn parse_optional_status(val: Option<&Value>) -> Option<u16> {
    match val {
        None | Some(Value::Null) => None,
        Some(Value::Number(n)) => n.as_u64().and_then(|v| u16::try_from(v).ok()),
        Some(Value::String(s)) => s.trim().parse::<u16>().ok(),
        Some(_) => None,
    }
}

fn map_error(
    status: u16,
    msg: String,
    server_time: Option<String>,
    snippet: Option<String>,
    retry_after: Option<Duration>,
    allow_auth_phrase: bool,
) -> DoodStreamError {
    if status == 401 || status == 403 || (allow_auth_phrase && is_auth_failure_msg(&msg)) {
        return DoodStreamError::Authentication {
            status,
            message: msg,
            server_time,
            snippet,
        };
    }
    if status == 429 {
        return DoodStreamError::RateLimit {
            status,
            message: msg,
            retry_after,
            server_time,
            snippet,
        };
    }
    if status == 404 {
        return DoodStreamError::NotFound {
            status,
            message: msg,
            server_time,
            snippet,
        };
    }
    DoodStreamError::Api {
        status,
        message: msg,
        server_time,
        snippet,
    }
}

fn make_snippet(body: &[u8], api_key: &str) -> Option<String> {
    let s = create_snippet(body, api_key, DEFAULT_SNIPPET_MAX_LEN);
    if s.is_empty() {
        None
    } else {
        Some(s)
    }
}

fn parse_envelope(
    resp: &HttpResponse,
    api_key: &str,
    max_retry_after: Duration,
) -> Result<(ResponseMetadata, Map<String, Value>), DoodStreamError> {
    let is_2xx = (200..=299).contains(&resp.status);
    let snippet = make_snippet(&resp.body, api_key);
    let retry_after = resp
        .retry_after
        .as_deref()
        .and_then(|h| parse_retry_after(h, max_retry_after));

    let parsed: Result<Value, _> = serde_json::from_slice(&resp.body);
    let obj = match parsed {
        Ok(Value::Object(map)) => map,
        _ => {
            let msg = if is_2xx {
                "invalid JSON response envelope".to_string()
            } else {
                format!("HTTP {} non-JSON response", resp.status)
            };
            return Err(map_error(
                resp.status,
                msg,
                None,
                snippet,
                retry_after,
                false,
            ));
        }
    };

    let msg_raw = obj
        .get("msg")
        .and_then(Value::as_str)
        .unwrap_or("")
        .to_string();
    let msg = redact_api_key(&msg_raw, api_key);
    let server_time = obj
        .get("server_time")
        .and_then(Value::as_str)
        .filter(|s| !s.is_empty())
        .map(ToString::to_string);
    let env_status_val = obj.get("status");
    let env_status = parse_optional_status(env_status_val);

    // Non-2xx HTTP status (including 3xx): override ONLY when envelope status ∈ {401, 403, 404, 429}.
    if !is_2xx {
        let effective_status = match env_status {
            Some(s @ (401 | 403 | 404 | 429)) => s,
            _ => resp.status,
        };
        let err_msg = if msg.is_empty() {
            format!("HTTP {} error", resp.status)
        } else {
            msg
        };
        return Err(map_error(
            effective_status,
            err_msg,
            server_time,
            snippet,
            retry_after,
            false,
        ));
    }

    // HTTP 2xx: MUST contain a valid status == 200 (int or numeric string).
    match env_status {
        Some(200) => Ok((
            ResponseMetadata {
                status: 200,
                msg,
                server_time,
            },
            obj,
        )),
        Some(other) => {
            let err_msg = if msg.is_empty() {
                format!("API error status {other}")
            } else {
                msg
            };
            Err(map_error(
                other,
                err_msg,
                server_time,
                snippet,
                retry_after,
                other == 401 || other == 403,
            ))
        }
        None => {
            // Missing/null status on HTTP 2xx: match ONLY the 3 canonical auth phrases.
            let is_missing_or_null = matches!(env_status_val, None | Some(Value::Null));
            if is_missing_or_null && is_auth_failure_msg(&msg) {
                return Err(DoodStreamError::Authentication {
                    status: 403,
                    message: msg,
                    server_time,
                    snippet,
                });
            }
            let err_msg = if msg.is_empty() {
                "missing or invalid envelope status".to_string()
            } else {
                format!("missing or invalid envelope status: {msg}")
            };
            Err(DoodStreamError::Api {
                status: resp.status,
                message: err_msg,
                server_time,
                snippet,
            })
        }
    }
}

fn api_shape_error(
    meta: &ResponseMetadata,
    message: impl Into<String>,
    body: &[u8],
    api_key: &str,
) -> DoodStreamError {
    DoodStreamError::Api {
        status: meta.status,
        message: redact_api_key(&message.into(), api_key),
        server_time: meta.server_time.clone(),
        snippet: make_snippet(body, api_key),
    }
}

fn parse_i64(val: Option<&Value>) -> Option<i64> {
    match val {
        Some(Value::Number(n)) => n
            .as_i64()
            .or_else(|| n.as_f64().filter(|f| f.is_finite()).map(|f| f as i64)),
        Some(Value::String(s)) => {
            let trimmed = s.trim();
            if trimmed.is_empty() {
                return Some(0);
            }
            trimmed.parse::<i64>().ok()
        }
        _ => None,
    }
}

fn req_i64(
    obj: &Map<String, Value>,
    keys: &[&str],
    meta: &ResponseMetadata,
    body: &[u8],
    api_key: &str,
) -> Result<i64, DoodStreamError> {
    for k in keys {
        if let Some(v) = obj.get(*k) {
            if let Some(n) = parse_i64(Some(v)) {
                return Ok(n);
            }
            return Err(api_shape_error(
                meta,
                format!("invalid integer field `{k}`"),
                body,
                api_key,
            ));
        }
    }
    Ok(0)
}

fn opt_str(obj: &Map<String, Value>, keys: &[&str]) -> String {
    for k in keys {
        if let Some(v) = obj.get(*k) {
            match v {
                Value::String(s) => return s.clone(),
                Value::Number(n) => return n.to_string(),
                Value::Bool(b) => return b.to_string(),
                _ => {}
            }
        }
    }
    String::new()
}

fn nullable_str(obj: &Map<String, Value>, keys: &[&str]) -> Option<String> {
    for k in keys {
        if let Some(v) = obj.get(*k) {
            match v {
                Value::Null => continue,
                Value::String(s) => {
                    if !s.is_empty() {
                        return Some(s.clone());
                    }
                }
                other => {
                    let s = other.to_string();
                    if !s.is_empty() {
                        return Some(s);
                    }
                }
            }
        }
    }
    None
}

fn parse_bool(val: Option<&Value>) -> Option<bool> {
    match val {
        Some(Value::Bool(b)) => Some(*b),
        Some(Value::Number(n)) => n.as_i64().map(|v| v != 0),
        Some(Value::String(s)) => match s.trim().to_ascii_lowercase().as_str() {
            "true" | "1" => Some(true),
            "false" | "0" => Some(false),
            _ => None,
        },
        _ => None,
    }
}

fn req_bool(
    obj: &Map<String, Value>,
    keys: &[&str],
    meta: &ResponseMetadata,
    body: &[u8],
    api_key: &str,
) -> Result<bool, DoodStreamError> {
    for k in keys {
        if let Some(v) = obj.get(*k) {
            if let Some(b) = parse_bool(Some(v)) {
                return Ok(b);
            }
            return Err(api_shape_error(
                meta,
                format!("invalid boolean field `{k}`"),
                body,
                api_key,
            ));
        }
    }
    Ok(false)
}

fn parse_file_list_item(
    val: &Value,
    meta: &ResponseMetadata,
    body: &[u8],
    api_key: &str,
) -> Result<FileListItem, DoodStreamError> {
    let obj = val.as_object().ok_or_else(|| {
        api_shape_error(meta, "expected file object in list", body, api_key)
    })?;
    Ok(FileListItem {
        download_url: opt_str(obj, &["download_url"]),
        single_img: opt_str(obj, &["single_img"]),
        file_code: opt_str(obj, &["file_code", "filecode"]),
        can_play: req_bool(obj, &["canplay"], meta, body, api_key)?,
        length: req_i64(obj, &["length"], meta, body, api_key)?,
        views: req_i64(obj, &["views"], meta, body, api_key)?,
        uploaded: opt_str(obj, &["uploaded"]),
        is_public: req_bool(obj, &["public"], meta, body, api_key)?,
        fld_id: opt_str(obj, &["fld_id", "folder_id"]),
        title: opt_str(obj, &["title"]),
    })
}

pub fn parse_account_info(resp: &HttpResponse, api_key: &str, max_retry_after: Duration) -> Result<AccountInfo, DoodStreamError> {
    let (meta, obj) = parse_envelope(resp, api_key, max_retry_after)?;
    let result = obj
        .get("result")
        .and_then(Value::as_object)
        .ok_or_else(|| api_shape_error(&meta, "expected object `result` for account/info", &resp.body, api_key))?;

    let (storage_left, is_storage_unlimited) = match result.get("storage_left") {
        None | Some(Value::Null) => (None, false),
        Some(Value::String(s)) if s.trim().eq_ignore_ascii_case("unlimited") => (None, true),
        Some(v) => {
            let n = parse_i64(Some(v)).ok_or_else(|| {
                api_shape_error(&meta, "invalid `storage_left` value", &resp.body, api_key)
            })?;
            (Some(n), false)
        }
    };

    // premim_expire falls back to premium_expire when missing OR empty "".
    let premium_expire = nullable_str(result, &["premim_expire", "premium_expire"]);

    Ok(AccountInfo {
        email: opt_str(result, &["email"]),
        balance: opt_str(result, &["balance"]),
        storage_used: req_i64(result, &["storage_used"], &meta, &resp.body, api_key)?,
        storage_left,
        is_storage_unlimited,
        premium_expire,
    })
}

pub fn parse_account_stats(
    resp: &HttpResponse,
    api_key: &str,
    max_retry_after: Duration,
) -> Result<Vec<AccountStat>, DoodStreamError> {
    let (meta, obj) = parse_envelope(resp, api_key, max_retry_after)?;
    let items = match obj.get("result") {
        None | Some(Value::Null) => return Ok(Vec::new()),
        Some(Value::Object(m)) if m.is_empty() => return Ok(Vec::new()),
        Some(Value::Array(arr)) => arr,
        Some(_) => {
            return Err(api_shape_error(
                &meta,
                "expected array or empty object `result` for account/stats",
                &resp.body,
                api_key,
            ));
        }
    };

    let mut out = Vec::with_capacity(items.len());
    for item in items {
        let m = item.as_object().ok_or_else(|| {
            api_shape_error(&meta, "expected stat object in account/stats", &resp.body, api_key)
        })?;
        out.push(AccountStat {
            profit_views: opt_str(m, &["profit_views"]),
            downloads: req_i64(m, &["downloads"], &meta, &resp.body, api_key)?,
            views: req_i64(m, &["views"], &meta, &resp.body, api_key)?,
            day: opt_str(m, &["day"]),
            profit_total: opt_str(m, &["profit_total"]),
        });
    }
    Ok(out)
}

fn require_array_or_null<'a>(
    obj: &'a Map<String, Value>,
    meta: &ResponseMetadata,
    body: &[u8],
    api_key: &str,
    endpoint: &str,
) -> Result<&'a [Value], DoodStreamError> {
    match obj.get("result") {
        None | Some(Value::Null) => Ok(&[]),
        Some(Value::Array(arr)) => Ok(arr.as_slice()),
        Some(_) => Err(api_shape_error(
            meta,
            format!("expected array or null `result` for {endpoint}"),
            body,
            api_key,
        )),
    }
}

pub fn parse_dmca_list(
    resp: &HttpResponse,
    api_key: &str,
    max_retry_after: Duration,
) -> Result<Vec<DmcaItem>, DoodStreamError> {
    let (meta, obj) = parse_envelope(resp, api_key, max_retry_after)?;
    let items = require_array_or_null(&obj, &meta, &resp.body, api_key, "dmca/list")?;
    let mut out = Vec::with_capacity(items.len());
    for item in items {
        let m = item.as_object().ok_or_else(|| {
            api_shape_error(&meta, "expected DMCA object in list", &resp.body, api_key)
        })?;
        out.push(DmcaItem {
            reported_on: opt_str(m, &["reported_on"]),
            protected_download: opt_str(m, &["protected_download", "protected_dl"]),
            protected_embed: opt_str(m, &["protected_embed"]),
            file_code: opt_str(m, &["file_code", "filecode"]),
            fld_id: opt_str(m, &["fld_id", "folder_id"]),
            disabled_on: opt_str(m, &["disabled_on"]),
        });
    }
    Ok(out)
}

pub fn parse_upload_server(
    resp: &HttpResponse,
    api_key: &str,
    max_retry_after: Duration,
) -> Result<UploadServer, DoodStreamError> {
    let (meta, obj) = parse_envelope(resp, api_key, max_retry_after)?;
    let url = obj
        .get("result")
        .and_then(Value::as_str)
        .filter(|s| !s.trim().is_empty())
        .ok_or_else(|| {
            api_shape_error(&meta, "expected non-empty string `result` for upload/server", &resp.body, api_key)
        })?;
    Ok(UploadServer {
        url: url.trim().to_string(),
    })
}

pub fn parse_uploaded_files(
    resp: &HttpResponse,
    api_key: &str,
    max_retry_after: Duration,
) -> Result<Vec<UploadedFile>, DoodStreamError> {
    let (meta, obj) = parse_envelope(resp, api_key, max_retry_after)?;
    let items = require_array_or_null(&obj, &meta, &resp.body, api_key, "uploadLocalFile")?;
    let mut out = Vec::with_capacity(items.len());
    for item in items {
        let m = item.as_object().ok_or_else(|| {
            api_shape_error(&meta, "expected uploaded file object", &resp.body, api_key)
        })?;
        out.push(UploadedFile {
            download_url: opt_str(m, &["download_url"]),
            single_img: opt_str(m, &["single_img"]),
            status: req_i64(m, &["status"], &meta, &resp.body, api_key)?,
            file_code: opt_str(m, &["filecode", "file_code"]),
            splash_img: opt_str(m, &["splash_img"]),
            can_play: req_bool(m, &["canplay"], &meta, &resp.body, api_key)?,
            size: req_i64(m, &["size"], &meta, &resp.body, api_key)?,
            length: req_i64(m, &["length"], &meta, &resp.body, api_key)?,
            uploaded: opt_str(m, &["uploaded"]),
            protected_embed: opt_str(m, &["protected_embed"]),
            protected_download: opt_str(m, &["protected_dl", "protected_download"]),
            title: opt_str(m, &["title"]),
        });
    }
    Ok(out)
}

pub fn parse_cloned_file(
    resp: &HttpResponse,
    api_key: &str,
    max_retry_after: Duration,
) -> Result<ClonedFile, DoodStreamError> {
    let (meta, obj) = parse_envelope(resp, api_key, max_retry_after)?;
    let result = obj
        .get("result")
        .and_then(Value::as_object)
        .ok_or_else(|| api_shape_error(&meta, "expected object `result` for file/clone", &resp.body, api_key))?;
    Ok(ClonedFile {
        embed_url: opt_str(result, &["embed_url"]),
        download_url: opt_str(result, &["download_url"]),
        protected_download: opt_str(result, &["protected_download", "protected_dl"]),
        protected_embed: opt_str(result, &["protected_embed"]),
        file_code: opt_str(result, &["filecode", "file_code"]),
    })
}

pub fn parse_remote_upload_added(
    resp: &HttpResponse,
    api_key: &str,
    max_retry_after: Duration,
) -> Result<RemoteUploadAdded, DoodStreamError> {
    let (meta, obj) = parse_envelope(resp, api_key, max_retry_after)?;
    let result = obj
        .get("result")
        .and_then(Value::as_object)
        .ok_or_else(|| api_shape_error(&meta, "expected object `result` for upload/url", &resp.body, api_key))?;
    Ok(RemoteUploadAdded {
        file_code: opt_str(result, &["filecode", "file_code"]),
        new_title: opt_str(&obj, &["new_title"]),
        total_slots: req_i64(&obj, &["total_slots"], &meta, &resp.body, api_key)?,
        used_slots: req_i64(&obj, &["used_slots"], &meta, &resp.body, api_key)?,
    })
}

pub fn parse_remote_upload_items(
    resp: &HttpResponse,
    api_key: &str,
    max_retry_after: Duration,
) -> Result<Vec<RemoteUploadItem>, DoodStreamError> {
    let (meta, obj) = parse_envelope(resp, api_key, max_retry_after)?;
    let items = require_array_or_null(&obj, &meta, &resp.body, api_key, "urlupload")?;
    let mut out = Vec::with_capacity(items.len());
    for item in items {
        let m = item.as_object().ok_or_else(|| {
            api_shape_error(&meta, "expected remote upload item object", &resp.body, api_key)
        })?;
        out.push(RemoteUploadItem {
            bytes_total: req_i64(m, &["bytes_total"], &meta, &resp.body, api_key)?,
            created: opt_str(m, &["created"]),
            remote_url: opt_str(m, &["remote_url"]),
            status: opt_str(m, &["status"]),
            file_code: opt_str(m, &["file_code", "filecode"]),
            bytes_downloaded: req_i64(m, &["bytes_downloaded"], &meta, &resp.body, api_key)?,
            fld_id: opt_str(m, &["folder_id", "fld_id"]),
        });
    }
    Ok(out)
}

pub fn parse_remote_upload_slots(
    resp: &HttpResponse,
    api_key: &str,
    max_retry_after: Duration,
) -> Result<RemoteUploadSlots, DoodStreamError> {
    let (meta, obj) = parse_envelope(resp, api_key, max_retry_after)?;
    Ok(RemoteUploadSlots {
        total_slots: req_i64(&obj, &["total_slots"], &meta, &resp.body, api_key)?,
        used_slots: req_i64(&obj, &["used_slots"], &meta, &resp.body, api_key)?,
    })
}

pub fn parse_remote_upload_action_result(
    resp: &HttpResponse,
    api_key: &str,
    max_retry_after: Duration,
) -> Result<RemoteUploadActionResult, DoodStreamError> {
    let (meta, _) = parse_envelope(resp, api_key, max_retry_after)?;
    Ok(RemoteUploadActionResult {
        msg: meta.msg,
        status: meta.status,
        server_time: meta.server_time,
    })
}

pub fn parse_created_folder(
    resp: &HttpResponse,
    api_key: &str,
    max_retry_after: Duration,
) -> Result<CreatedFolder, DoodStreamError> {
    let (meta, obj) = parse_envelope(resp, api_key, max_retry_after)?;
    let result = obj
        .get("result")
        .and_then(Value::as_object)
        .ok_or_else(|| api_shape_error(&meta, "expected object `result` for folder/create", &resp.body, api_key))?;
    Ok(CreatedFolder {
        fld_id: opt_str(result, &["fld_id", "folder_id"]),
    })
}

pub fn parse_bool_result(resp: &HttpResponse, api_key: &str, max_retry_after: Duration) -> Result<bool, DoodStreamError> {
    let (meta, obj) = parse_envelope(resp, api_key, max_retry_after)?;
    match obj.get("result") {
        Some(v) => parse_bool(Some(v)).ok_or_else(|| {
            api_shape_error(&meta, "expected boolean or string boolean `result`", &resp.body, api_key)
        }),
        None => Err(api_shape_error(
            &meta,
            "missing boolean `result`",
            &resp.body,
            api_key,
        )),
    }
}

pub fn parse_folder_contents(
    resp: &HttpResponse,
    api_key: &str,
    max_retry_after: Duration,
) -> Result<FolderContents, DoodStreamError> {
    let (meta, obj) = parse_envelope(resp, api_key, max_retry_after)?;
    let result = obj
        .get("result")
        .and_then(Value::as_object)
        .ok_or_else(|| api_shape_error(&meta, "expected object `result` for folder/list", &resp.body, api_key))?;

    let folders = match result.get("folders") {
        None | Some(Value::Null) => Vec::new(),
        Some(Value::Array(arr)) => {
            let mut list = Vec::with_capacity(arr.len());
            for item in arr {
                let m = item.as_object().ok_or_else(|| {
                    api_shape_error(&meta, "expected folder object in folder/list", &resp.body, api_key)
                })?;
                list.push(FolderItem {
                    name: opt_str(m, &["name"]),
                    code: opt_str(m, &["code"]),
                    fld_id: opt_str(m, &["fld_id", "folder_id"]),
                });
            }
            list
        }
        Some(_) => {
            return Err(api_shape_error(
                &meta,
                "expected array or null `folders` in folder/list",
                &resp.body,
                api_key,
            ));
        }
    };

    let files = match result.get("files") {
        None | Some(Value::Null) => Vec::new(),
        Some(Value::Array(arr)) => {
            let mut list = Vec::with_capacity(arr.len());
            for item in arr {
                list.push(parse_file_list_item(item, &meta, &resp.body, api_key)?);
            }
            list
        }
        Some(_) => {
            return Err(api_shape_error(
                &meta,
                "expected array or null `files` in folder/list",
                &resp.body,
                api_key,
            ));
        }
    };

    Ok(FolderContents { folders, files })
}

pub fn parse_file_list_page(
    resp: &HttpResponse,
    api_key: &str,
    max_retry_after: Duration,
) -> Result<FileListPage, DoodStreamError> {
    let (meta, obj) = parse_envelope(resp, api_key, max_retry_after)?;
    let result = obj
        .get("result")
        .and_then(Value::as_object)
        .ok_or_else(|| api_shape_error(&meta, "expected object `result` for file/list", &resp.body, api_key))?;

    let files = match result.get("files") {
        None | Some(Value::Null) => Vec::new(),
        Some(Value::Array(arr)) => {
            let mut list = Vec::with_capacity(arr.len());
            for item in arr {
                list.push(parse_file_list_item(item, &meta, &resp.body, api_key)?);
            }
            list
        }
        Some(_) => {
            return Err(api_shape_error(
                &meta,
                "expected array or null `files` in file/list",
                &resp.body,
                api_key,
            ));
        }
    };

    Ok(FileListPage {
        total_pages: req_i64(result, &["total_pages"], &meta, &resp.body, api_key)?,
        results_total: req_i64(result, &["results_total"], &meta, &resp.body, api_key)?,
        results: req_i64(result, &["results"], &meta, &resp.body, api_key)?,
        files,
    })
}

pub fn parse_file_status_list(
    resp: &HttpResponse,
    api_key: &str,
    max_retry_after: Duration,
) -> Result<Vec<FileStatusItem>, DoodStreamError> {
    let (meta, obj) = parse_envelope(resp, api_key, max_retry_after)?;
    let items = require_array_or_null(&obj, &meta, &resp.body, api_key, "file/check")?;
    let mut out = Vec::with_capacity(items.len());
    for item in items {
        let m = item.as_object().ok_or_else(|| {
            api_shape_error(&meta, "expected status object in file/check", &resp.body, api_key)
        })?;
        out.push(FileStatusItem {
            status: opt_str(m, &["status"]),
            file_code: opt_str(m, &["filecode", "file_code"]),
        });
    }
    Ok(out)
}

pub fn parse_file_info_list(
    resp: &HttpResponse,
    api_key: &str,
    max_retry_after: Duration,
) -> Result<Vec<FileInfoItem>, DoodStreamError> {
    let (meta, obj) = parse_envelope(resp, api_key, max_retry_after)?;
    let items = require_array_or_null(&obj, &meta, &resp.body, api_key, "file/info")?;
    let mut out = Vec::with_capacity(items.len());
    for item in items {
        let m = item.as_object().ok_or_else(|| {
            api_shape_error(&meta, "expected info object in file/info", &resp.body, api_key)
        })?;
        out.push(FileInfoItem {
            single_img: opt_str(m, &["single_img"]),
            status: req_i64(m, &["status"], &meta, &resp.body, api_key)?,
            file_code: opt_str(m, &["filecode", "file_code"]),
            splash_img: opt_str(m, &["splash_img"]),
            can_play: req_bool(m, &["canplay"], &meta, &resp.body, api_key)?,
            size: req_i64(m, &["size"], &meta, &resp.body, api_key)?,
            views: req_i64(m, &["views"], &meta, &resp.body, api_key)?,
            length: req_i64(m, &["length"], &meta, &resp.body, api_key)?,
            uploaded: opt_str(m, &["uploaded"]),
            last_view: nullable_str(m, &["last_view"]),
            protected_embed: opt_str(m, &["protected_embed"]),
            protected_download: opt_str(m, &["protected_dl", "protected_download"]),
            title: opt_str(m, &["title"]),
        });
    }
    Ok(out)
}

pub fn parse_file_image_list(
    resp: &HttpResponse,
    api_key: &str,
    max_retry_after: Duration,
) -> Result<Vec<FileImageItem>, DoodStreamError> {
    let (meta, obj) = parse_envelope(resp, api_key, max_retry_after)?;
    let items = require_array_or_null(&obj, &meta, &resp.body, api_key, "file/image")?;
    let mut out = Vec::with_capacity(items.len());
    for item in items {
        let m = item.as_object().ok_or_else(|| {
            api_shape_error(&meta, "expected image object in file/image", &resp.body, api_key)
        })?;
        out.push(FileImageItem {
            status: req_i64(m, &["status"], &meta, &resp.body, api_key)?,
            file_code: opt_str(m, &["filecode", "file_code"]),
            title: opt_str(m, &["title"]),
            single_img: opt_str(m, &["single_img"]),
            thumb_img: opt_str(m, &["thumb_img"]),
            splash_img: opt_str(m, &["splash_img"]),
        });
    }
    Ok(out)
}

pub fn parse_search_videos(
    resp: &HttpResponse,
    api_key: &str,
    max_retry_after: Duration,
) -> Result<Vec<FileListItem>, DoodStreamError> {
    let (meta, obj) = parse_envelope(resp, api_key, max_retry_after)?;
    let items = match obj.get("result") {
        None | Some(Value::Null) => return Ok(Vec::new()),
        Some(Value::Object(m)) if m.is_empty() => return Ok(Vec::new()),
        Some(Value::String(s)) => {
            let norm = s.trim().to_ascii_lowercase();
            if norm.is_empty() || norm == "true" || norm == "false" {
                return Ok(Vec::new());
            }
            return Err(api_shape_error(
                &meta,
                format!("unexpected string `result` for search/videos: {s}"),
                &resp.body,
                api_key,
            ));
        }
        Some(Value::Array(arr)) => arr,
        Some(_) => {
            return Err(api_shape_error(
                &meta,
                "expected array, empty object, null, or doc boolean string for search/videos",
                &resp.body,
                api_key,
            ));
        }
    };

    let mut out = Vec::with_capacity(items.len());
    for item in items {
        out.push(parse_file_list_item(item, &meta, &resp.body, api_key)?);
    }
    Ok(out)
}
