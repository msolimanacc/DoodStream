pub mod account_service;
pub mod extras_service;
pub mod files_service;
pub mod folders_service;
pub mod remote_upload_service;
pub mod upload_service;

pub use account_service::AccountService;
pub use extras_service::ExtrasService;
pub use files_service::FileService;
pub use folders_service::FolderService;
pub use remote_upload_service::RemoteUploadService;
pub use upload_service::UploadService;

use url::Url;

use crate::domain::errors::DoodStreamError;
use crate::infrastructure::retry_transport::days_in_month;

pub(crate) fn require_non_empty(value: &str, param: &str) -> Result<String, DoodStreamError> {
    let trimmed = value.trim();
    if trimmed.is_empty() {
        return Err(DoodStreamError::Validation {
            param: param.to_string(),
            message: format!("{param} must not be empty"),
        });
    }
    Ok(trimmed.to_string())
}

pub(crate) fn require_positive_i64(value: i64, param: &str) -> Result<(), DoodStreamError> {
    if value <= 0 {
        return Err(DoodStreamError::Validation {
            param: param.to_string(),
            message: format!("{param} must be greater than 0"),
        });
    }
    Ok(())
}

pub(crate) fn require_range_i64(
    value: i64,
    min: i64,
    max: i64,
    param: &str,
) -> Result<(), DoodStreamError> {
    if value < min || value > max {
        return Err(DoodStreamError::Validation {
            param: param.to_string(),
            message: format!("{param} must be between {min} and {max}"),
        });
    }
    Ok(())
}

pub(crate) fn validate_http_url(value: &str, param: &str) -> Result<String, DoodStreamError> {
    let trimmed = require_non_empty(value, param)?;
    let parsed = Url::parse(&trimmed).map_err(|_| DoodStreamError::Validation {
        param: param.to_string(),
        message: format!("{param} must be an absolute http or https URL"),
    })?;
    let scheme = parsed.scheme();
    if (scheme != "http" && scheme != "https") || parsed.host_str().is_none() {
        return Err(DoodStreamError::Validation {
            param: param.to_string(),
            message: format!("{param} must be an absolute http or https URL"),
        });
    }
    Ok(trimmed)
}

pub(crate) fn validate_iso_date(value: &str, param: &str) -> Result<String, DoodStreamError> {
    let trimmed = value.trim();
    let bytes = trimmed.as_bytes();
    if bytes.len() != 10 || bytes[4] != b'-' || bytes[7] != b'-' {
        return Err(DoodStreamError::Validation {
            param: param.to_string(),
            message: format!("{param} must be in YYYY-MM-DD format"),
        });
    }
    let year: i64 = parse_digits(&trimmed[0..4], param)?;
    let month: u32 = parse_digits(&trimmed[5..7], param)?;
    let day: u32 = parse_digits(&trimmed[8..10], param)?;
    if !(1..=12).contains(&month) || day == 0 || day > days_in_month(year, month) {
        return Err(DoodStreamError::Validation {
            param: param.to_string(),
            message: format!("{param} must be a valid calendar date (YYYY-MM-DD)"),
        });
    }
    Ok(trimmed.to_string())
}

pub(crate) fn validate_created_timestamp(value: &str) -> Result<String, DoodStreamError> {
    let trimmed = value.trim();
    if trimmed.is_empty() {
        return Err(DoodStreamError::Validation {
            param: "created".to_string(),
            message: "created timestamp must not be empty or whitespace".to_string(),
        });
    }
    let bytes = trimmed.as_bytes();
    if bytes.len() != 19
        || bytes[4] != b'-'
        || bytes[7] != b'-'
        || bytes[10] != b' '
        || bytes[13] != b':'
        || bytes[16] != b':'
    {
        return Err(DoodStreamError::Validation {
            param: "created".to_string(),
            message: "created timestamp must be in YYYY-MM-DD HH:MM:SS format".to_string(),
        });
    }
    let year: i64 = parse_digits(&trimmed[0..4], "created")?;
    let month: u32 = parse_digits(&trimmed[5..7], "created")?;
    let day: u32 = parse_digits(&trimmed[8..10], "created")?;
    let hour: u32 = parse_digits(&trimmed[11..13], "created")?;
    let minute: u32 = parse_digits(&trimmed[14..16], "created")?;
    let second: u32 = parse_digits(&trimmed[17..19], "created")?;

    if !(1..=12).contains(&month)
        || day == 0
        || day > days_in_month(year, month)
        || hour > 23
        || minute > 59
        || second > 59
    {
        return Err(DoodStreamError::Validation {
            param: "created".to_string(),
            message: "created timestamp must be a valid calendar date and time (YYYY-MM-DD HH:MM:SS)"
                .to_string(),
        });
    }
    Ok(trimmed.to_string())
}

fn parse_digits<T: std::str::FromStr>(s: &str, param: &str) -> Result<T, DoodStreamError> {
    if !s.bytes().all(|b| b.is_ascii_digit()) {
        return Err(DoodStreamError::Validation {
            param: param.to_string(),
            message: format!("{param} contains invalid non-digit characters"),
        });
    }
    s.parse::<T>().map_err(|_| DoodStreamError::Validation {
        param: param.to_string(),
        message: format!("{param} contains invalid numeric component"),
    })
}

pub(crate) fn validate_file_codes(codes: &[&str]) -> Result<String, DoodStreamError> {
    if codes.is_empty() {
        return Err(DoodStreamError::Validation {
            param: "file_codes".to_string(),
            message: "at least one file code is required".to_string(),
        });
    }
    let mut cleaned = Vec::with_capacity(codes.len());
    for code in codes {
        let trimmed = code.trim();
        if trimmed.is_empty() {
            return Err(DoodStreamError::Validation {
                param: "file_codes".to_string(),
                message: "file code entries must not be empty".to_string(),
            });
        }
        cleaned.push(trimmed);
    }
    Ok(cleaned.join(","))
}
