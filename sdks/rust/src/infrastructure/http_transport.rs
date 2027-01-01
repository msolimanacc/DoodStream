use std::fmt;

use reqwest::header::RETRY_AFTER;
use reqwest::multipart::{Form, Part};
use reqwest::redirect::Policy;
use reqwest::{Body, Client};
use url::form_urlencoded;
use url::Url;

use crate::domain::config::DoodStreamConfig;
use crate::domain::errors::DoodStreamError;
use crate::domain::ports::{
    BoxFuture, HttpResponse, HttpTransport, MultipartFilePart, UploadPayload,
};

use super::redact::{
    redact_api_key, sanitize_content_type, sanitize_form_value, strip_control_chars,
};

/// `reqwest`-backed [`HttpTransport`] with streaming multipart uploads and strict error redaction.
pub struct ReqwestHttpTransport {
    api_client: Client,
    upload_client: Client,
    base_url: String,
    api_key: String,
}

impl ReqwestHttpTransport {
    pub fn new(config: &DoodStreamConfig) -> Result<Self, DoodStreamError> {
        let api_client = Client::builder()
            .user_agent(&config.user_agent)
            .timeout(config.timeout)
            .redirect(Policy::none())
            .build()
            .map_err(|e| {
                let is_timeout = e.is_timeout();
                DoodStreamError::Network {
                    message: redact_api_key(&e.without_url().to_string(), &config.api_key),
                    is_timeout,
                }
            })?;

        // Disable automatic redirect-following so 307/308 cannot fail attempting to
        // replay a consumed non-replayable upload stream or forward secrets.
        let upload_client = Client::builder()
            .user_agent(&config.user_agent)
            .timeout(config.upload_timeout)
            .redirect(Policy::none())
            .build()
            .map_err(|e| {
                let is_timeout = e.is_timeout();
                DoodStreamError::Network {
                    message: redact_api_key(&e.without_url().to_string(), &config.api_key),
                    is_timeout,
                }
            })?;

        Ok(Self {
            api_client,
            upload_client,
            base_url: config.base_url.trim_end_matches('/').to_string(),
            api_key: config.api_key.clone(),
        })
    }

    fn sanitize_reqwest_error(&self, err: reqwest::Error) -> DoodStreamError {
        let is_timeout = err.is_timeout();
        let stripped = err.without_url();
        let message = redact_api_key(&stripped.to_string(), &self.api_key);
        DoodStreamError::Network {
            message,
            is_timeout,
        }
    }

    fn build_upload_url(&self, absolute_url: &str) -> Result<Url, DoodStreamError> {
        let mut parsed = Url::parse(absolute_url).map_err(|_| DoodStreamError::Validation {
            param: "upload_server_url".to_string(),
            message: "upload server URL must be an absolute http or https URL".to_string(),
        })?;
        let scheme = parsed.scheme();
        if (scheme != "http" && scheme != "https") || parsed.host_str().is_none() {
            return Err(DoodStreamError::Validation {
                param: "upload_server_url".to_string(),
                message: "upload server URL must be an absolute http or https URL".to_string(),
            });
        }
        let encoded_key: String = form_urlencoded::byte_serialize(self.api_key.as_bytes()).collect();
        let new_query = match parsed.query() {
            None | Some("") => encoded_key,
            Some(existing) => format!("{existing}&{encoded_key}"),
        };
        parsed.set_query(Some(&new_query));
        Ok(parsed)
    }

    fn build_api_url(
        &self,
        path: &str,
        query: &[(String, String)],
    ) -> Result<Url, DoodStreamError> {
        let joined = format!("{}{}", self.base_url, path);
        let mut url = Url::parse(&joined).map_err(|_| DoodStreamError::Validation {
            param: "base_url".to_string(),
            message: "failed to construct request URL".to_string(),
        })?;
        {
            let mut pairs = url.query_pairs_mut();
            pairs.append_pair("key", &self.api_key);
            for (k, v) in query {
                pairs.append_pair(k, v);
            }
        }
        Ok(url)
    }

    async fn read_response(
        &self,
        resp: reqwest::Response,
    ) -> Result<HttpResponse, DoodStreamError> {
        let status = resp.status().as_u16();
        let retry_after = resp
            .headers()
            .get(RETRY_AFTER)
            .and_then(|v| v.to_str().ok())
            .map(ToString::to_string);
        let body = resp
            .bytes()
            .await
            .map_err(|e| self.sanitize_reqwest_error(e))?
            .to_vec();
        Ok(HttpResponse {
            status,
            body,
            retry_after,
        })
    }
}

impl fmt::Debug for ReqwestHttpTransport {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("ReqwestHttpTransport")
            .field("base_url", &redact_api_key(&self.base_url, &self.api_key))
            .field("api_key", &"[REDACTED]")
            .finish()
    }
}

impl HttpTransport for ReqwestHttpTransport {
    fn get<'a>(
        &'a self,
        path: &'a str,
        query: &'a [(String, String)],
        _idempotent: bool,
    ) -> BoxFuture<'a, Result<HttpResponse, DoodStreamError>> {
        Box::pin(async move {
            let url = self.build_api_url(path, query)?;
            let resp = self
                .api_client
                .get(url)
                .send()
                .await
                .map_err(|e| self.sanitize_reqwest_error(e))?;
            self.read_response(resp).await
        })
    }

    fn post_multipart<'a>(
        &'a self,
        absolute_url: &'a str,
        fields: &'a [(String, String)],
        file_part: MultipartFilePart,
    ) -> BoxFuture<'a, Result<HttpResponse, DoodStreamError>> {
        Box::pin(async move {
            let url = self.build_upload_url(absolute_url)?;
            let MultipartFilePart {
                field_name,
                filename,
                content_type,
                payload,
            } = file_part;

            let (stream, content_length) = match payload {
                UploadPayload::NonReplayable {
                    stream,
                    content_length,
                } => (stream, content_length),
                UploadPayload::Replayable(factory) => factory().await?,
            };

            let body = Body::wrap_stream(stream);
            let safe_name = strip_control_chars(&filename);
            let mut part = match content_length {
                Some(len) => Part::stream_with_length(body, len),
                None => Part::stream(body),
            }
            .file_name(safe_name);

            if let Some(ct) = content_type {
                let clean_ct = sanitize_content_type(&ct);
                if !clean_ct.is_empty() {
                    part = part.mime_str(&clean_ct).map_err(|_| DoodStreamError::Validation {
                        param: "content_type".to_string(),
                        message: "invalid multipart Content-Type".to_string(),
                    })?;
                }
            }

            let mut form = Form::new();
            for (k, v) in fields {
                form = form.text(sanitize_form_value(k), sanitize_form_value(v));
            }
            form = form.part(sanitize_form_value(&field_name), part);

            let resp = self
                .upload_client
                .post(url)
                .multipart(form)
                .send()
                .await
                .map_err(|e| self.sanitize_reqwest_error(e))?;
            self.read_response(resp).await
        })
    }
}
