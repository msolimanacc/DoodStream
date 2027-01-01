use std::fmt;
use std::sync::Arc;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use crate::domain::config::RetryPolicy;
use crate::domain::errors::DoodStreamError;
use crate::domain::ports::{
    BoxFuture, HttpResponse, HttpTransport, MultipartFilePart, RateLimiter, UploadPayload,
};

use super::parsers::extract_envelope_status;
use super::redact::redact_api_key;

/// Transport decorator that enforces optional rate limiting and idempotency-safe retries
/// around every attempt (including custom `HttpTransport` implementations).
pub struct RetryTransport {
    inner: Arc<dyn HttpTransport>,
    policy: RetryPolicy,
    rate_limiter: Option<Arc<dyn RateLimiter>>,
    api_key: String,
    rng: Arc<dyn Fn() -> f64 + Send + Sync>,
}

impl RetryTransport {
    pub fn new(
        inner: Arc<dyn HttpTransport>,
        policy: RetryPolicy,
        rate_limiter: Option<Arc<dyn RateLimiter>>,
        api_key: String,
        rng: Option<Arc<dyn Fn() -> f64 + Send + Sync>>,
    ) -> Self {
        Self {
            inner,
            policy,
            rate_limiter,
            api_key,
            rng: rng.unwrap_or_else(|| Arc::new(pseudo_random_unit)),
        }
    }

    async fn acquire_rate_limit(&self) -> Result<(), DoodStreamError> {
        if let Some(limiter) = &self.rate_limiter {
            limiter.acquire().await?;
        }
        Ok(())
    }

    fn compute_backoff(&self, attempt: u32, retry_after_header: Option<&str>) -> Duration {
        if let Some(header) = retry_after_header {
            if let Some(ra) = parse_retry_after(header, self.policy.max_retry_after) {
                return ra;
            }
        }
        let base_secs = self.policy.base_delay.as_secs_f64();
        let max_secs = self.policy.max_delay.as_secs_f64();
        if !base_secs.is_finite() || base_secs <= 0.0 || !max_secs.is_finite() || max_secs <= 0.0 {
            return Duration::ZERO;
        }
        let exp = if attempt >= 31 {
            f64::INFINITY
        } else {
            2.0_f64.powi(attempt as i32)
        };
        let mut secs = base_secs * exp;
        if !secs.is_finite() || secs > max_secs {
            secs = max_secs;
        }
        let jitter = self.policy.jitter.clamp(0.0, 1.0);
        if jitter > 0.0 {
            let r = (self.rng)().clamp(0.0, 1.0);
            let factor = (1.0 - jitter) + (2.0 * jitter * r);
            secs = (secs * factor).clamp(0.0, max_secs);
        }
        duration_from_secs_clamped(secs, self.policy.max_delay)
    }

    fn is_rate_limited(resp: &HttpResponse) -> bool {
        if resp.status == 429 {
            return true;
        }
        extract_envelope_status(&resp.body) == Some(429)
    }

    fn is_transient_5xx(resp: &HttpResponse) -> bool {
        (500..=599).contains(&resp.status) && !Self::is_rate_limited(resp)
    }
}

impl fmt::Debug for RetryTransport {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("RetryTransport")
            .field("inner", &self.inner)
            .field("policy", &self.policy)
            .field("rate_limiter", &self.rate_limiter.is_some())
            .field("api_key", &"[REDACTED]")
            .finish()
    }
}

impl HttpTransport for RetryTransport {
    fn get<'a>(
        &'a self,
        path: &'a str,
        query: &'a [(String, String)],
        idempotent: bool,
    ) -> BoxFuture<'a, Result<HttpResponse, DoodStreamError>> {
        Box::pin(async move {
            let mut attempt: u32 = 0;
            loop {
                self.acquire_rate_limit().await?;
                match self.inner.get(path, query, idempotent).await {
                    Ok(resp) => {
                        let rate_limited = Self::is_rate_limited(&resp);
                        let retryable_5xx = idempotent && Self::is_transient_5xx(&resp);
                        if (rate_limited || retryable_5xx) && attempt < self.policy.max_retries {
                            let delay =
                                self.compute_backoff(attempt, resp.retry_after.as_deref());
                            if !delay.is_zero() {
                                tokio::time::sleep(delay).await;
                            }
                            attempt += 1;
                            continue;
                        }
                        return Ok(resp);
                    }
                    Err(err) => {
                        if idempotent && is_retryable_network_error(&err) && attempt < self.policy.max_retries {
                            let delay = self.compute_backoff(attempt, None);
                            if !delay.is_zero() {
                                tokio::time::sleep(delay).await;
                            }
                            attempt += 1;
                            continue;
                        }
                        return Err(sanitize_err(err, &self.api_key));
                    }
                }
            }
        })
    }

    fn post_multipart<'a>(
        &'a self,
        absolute_url: &'a str,
        fields: &'a [(String, String)],
        file_part: MultipartFilePart,
    ) -> BoxFuture<'a, Result<HttpResponse, DoodStreamError>> {
        Box::pin(async move {
            let MultipartFilePart {
                field_name,
                filename,
                content_type,
                payload,
            } = file_part;

            match payload {
                UploadPayload::NonReplayable {
                    stream,
                    content_length,
                } => {
                    // Never buffer or retry non-replayable streams.
                    self.acquire_rate_limit().await?;
                    let part = MultipartFilePart {
                        field_name,
                        filename,
                        content_type,
                        payload: UploadPayload::NonReplayable {
                            stream,
                            content_length,
                        },
                    };
                    self.inner
                        .post_multipart(absolute_url, fields, part)
                        .await
                        .map_err(|e| sanitize_err(e, &self.api_key))
                }
                UploadPayload::Replayable(factory) => {
                    let mut attempt: u32 = 0;
                    loop {
                        self.acquire_rate_limit().await?;
                        let part = MultipartFilePart {
                            field_name: field_name.clone(),
                            filename: filename.clone(),
                            content_type: content_type.clone(),
                            payload: UploadPayload::Replayable(factory.clone()),
                        };
                        let resp = self
                            .inner
                            .post_multipart(absolute_url, fields, part)
                            .await
                            .map_err(|e| sanitize_err(e, &self.api_key))?;

                        // Retry ONLY 429 (HTTP or API-level) on replayable uploads; NEVER 5xx.
                        if Self::is_rate_limited(&resp) && attempt < self.policy.max_retries {
                            let delay =
                                self.compute_backoff(attempt, resp.retry_after.as_deref());
                            if !delay.is_zero() {
                                tokio::time::sleep(delay).await;
                            }
                            attempt += 1;
                            continue;
                        }
                        return Ok(resp);
                    }
                }
            }
        })
    }
}

fn is_retryable_network_error(err: &DoodStreamError) -> bool {
    matches!(err, DoodStreamError::Network { .. })
}

fn sanitize_err(err: DoodStreamError, api_key: &str) -> DoodStreamError {
    match err {
        DoodStreamError::Network {
            message,
            is_timeout,
        } => DoodStreamError::Network {
            message: redact_api_key(&message, api_key),
            is_timeout,
        },
        other => other,
    }
}

fn pseudo_random_unit() -> f64 {
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.subsec_nanos())
        .unwrap_or(0);
    // Simple stateless mixing for jitter.
    let mixed = nanos.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
    (mixed as f64) / (u32::MAX as f64)
}

fn duration_from_secs_clamped(secs: f64, max: Duration) -> Duration {
    let max_secs = max.as_secs_f64();
    if !secs.is_finite() || secs <= 0.0 {
        return Duration::ZERO;
    }
    if secs >= max_secs {
        return max;
    }
    Duration::from_secs_f64(secs)
}

/// Parses a `Retry-After` header value as either numeric seconds (guarding against
/// `NaN`, `Inf`, `-Inf`, negative values, and `f64`/`u64` overflow) or an HTTP-date.
pub fn parse_retry_after(raw: &str, max_retry_after: Duration) -> Option<Duration> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }

    // Try numeric delta-seconds first.
    if let Ok(secs) = trimmed.parse::<f64>() {
        if secs.is_nan() || secs < 0.0 {
            return None;
        }
        if secs.is_infinite() {
            // Distinguish raw "inf"/"infinity" strings from huge numeric overflow like "1e308".
            let lower = trimmed.to_ascii_lowercase();
            if lower.contains("inf") {
                return None;
            }
            return Some(max_retry_after);
        }
        let max_secs = max_retry_after.as_secs_f64();
        if secs >= max_secs {
            return Some(max_retry_after);
        }
        return Some(Duration::from_secs_f64(secs));
    }

    // Try HTTP-date (IMF-fixdate / RFC 850 / asctime).
    let target_unix = parse_http_date_unix(trimmed)?;
    let now_unix = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .ok()?
        .as_secs() as i64;
    let delta = target_unix.saturating_sub(now_unix);
    if delta <= 0 {
        return Some(Duration::ZERO);
    }
    let delta_u64 = delta as u64;
    if delta_u64 >= max_retry_after.as_secs() {
        return Some(max_retry_after);
    }
    Some(Duration::from_secs(delta_u64))
}

/// Parses RFC 7231 HTTP dates into Unix epoch seconds (UTC).
fn parse_http_date_unix(input: &str) -> Option<i64> {
    // Strip optional weekday prefix ("Sun, ", "Sunday, ", or "Sun ").
    let rest = if let Some((_, after_comma)) = input.split_once(',') {
        after_comma.trim()
    } else {
        input.trim()
    };

    let parts: Vec<&str> = rest.split_whitespace().collect();
    // IMF-fixdate: "21 Oct 2015 07:28:00 GMT" (5 parts)
    // RFC 850:     "21-Oct-15 07:28:00 GMT" (3 parts)
    // asctime:     "Sun Oct 21 07:28:00 2015" (5 parts)
    let (day, month, year, hms) = if parts.len() == 5 && parts[4].eq_ignore_ascii_case("GMT") {
        let day: u32 = parts[0].parse().ok()?;
        let month = parse_month(parts[1])?;
        let year: i64 = parts[2].parse().ok()?;
        (day, month, year, parts[3])
    } else if parts.len() == 3 && parts[2].eq_ignore_ascii_case("GMT") {
        let dmy: Vec<&str> = parts[0].split('-').collect();
        if dmy.len() != 3 {
            return None;
        }
        let day: u32 = dmy[0].parse().ok()?;
        let month = parse_month(dmy[1])?;
        let mut year: i64 = dmy[2].parse().ok()?;
        if year < 100 {
            year += if year >= 70 { 1900 } else { 2000 };
        }
        (day, month, year, parts[1])
    } else if parts.len() == 5 {
        let month = parse_month(parts[1])?;
        let day: u32 = parts[2].parse().ok()?;
        let year: i64 = parts[4].parse().ok()?;
        (day, month, year, parts[3])
    } else {
        return None;
    };

    let hms_parts: Vec<&str> = hms.split(':').collect();
    if hms_parts.len() != 3 {
        return None;
    }
    let hour: u32 = hms_parts[0].parse().ok()?;
    let min: u32 = hms_parts[1].parse().ok()?;
    let sec: u32 = hms_parts[2].parse().ok()?;

    if !(1..=12).contains(&month)
        || day == 0
        || day > days_in_month(year, month)
        || hour > 23
        || min > 59
        || sec > 59
    {
        return None;
    }

    let days = days_from_civil(year, month, day);
    let secs = days
        .checked_mul(86_400)?
        .checked_add(i64::from(hour) * 3_600 + i64::from(min) * 60 + i64::from(sec))?;
    Some(secs)
}

fn parse_month(s: &str) -> Option<u32> {
    if !s.is_ascii() {
        return None;
    }
    let prefix = s.get(..3)?;
    match prefix.to_ascii_lowercase().as_str() {
        "jan" => Some(1),
        "feb" => Some(2),
        "mar" => Some(3),
        "apr" => Some(4),
        "may" => Some(5),
        "jun" => Some(6),
        "jul" => Some(7),
        "aug" => Some(8),
        "sep" => Some(9),
        "oct" => Some(10),
        "nov" => Some(11),
        "dec" => Some(12),
        _ => None,
    }
}

pub(crate) fn is_leap_year(year: i64) -> bool {
    (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
}

pub(crate) fn days_in_month(year: i64, month: u32) -> u32 {
    match month {
        1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
        4 | 6 | 9 | 11 => 30,
        2 => {
            if is_leap_year(year) {
                29
            } else {
                28
            }
        }
        _ => 0,
    }
}

/// Howard Hinnant's civil-to-days algorithm (days since 1970-01-01).
fn days_from_civil(y: i64, m: u32, d: u32) -> i64 {
    let m = i64::from(m);
    let d = i64::from(d);
    let y = y - if m <= 2 { 1 } else { 0 };
    let era = if y >= 0 { y } else { y - 399 } / 400;
    let yoe = y - era * 400;
    let doy = (153 * (m + if m > 2 { -3 } else { 9 }) + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + doe - 719_468
}
