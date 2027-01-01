use std::fs;
use std::path::PathBuf;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::Duration;

use doodstream_sdk::{
    DoodStreamClient, DoodStreamConfig, DoodStreamError, ReplayableStreamFactory, RetryPolicy,
};
use futures_util::stream;
use reqwest::StatusCode;
use wiremock::matchers::{method, path};
use wiremock::{Mock, MockServer, Request, Respond, ResponseTemplate};

const TEST_KEY: &str = "upload_secret_key_456";

fn fixture(name: &str) -> String {
    let p = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../spec/fixtures")
        .join(name);
    fs::read_to_string(&p).unwrap_or_else(|e| panic!("failed to read fixture {}: {}", p.display(), e))
}

fn client_for(server: &MockServer, max_retries: u32) -> DoodStreamClient {
    let cfg = DoodStreamConfig::new(TEST_KEY)
        .base_url(server.uri())
        .retry_policy(RetryPolicy {
            max_retries,
            base_delay: Duration::from_millis(1),
            max_delay: Duration::from_millis(5),
            max_retry_after: Duration::from_secs(5),
            jitter: 0.0,
        });
    DoodStreamClient::from_config(cfg).expect("client")
}

#[derive(Clone)]
struct SequenceResponder {
    calls: Arc<AtomicUsize>,
    first: (u16, String),
    second: (u16, String),
}

impl Respond for SequenceResponder {
    fn respond(&self, _req: &Request) -> ResponseTemplate {
        let n = self.calls.fetch_add(1, Ordering::SeqCst);
        let (code, body) = if n == 0 { &self.first } else { &self.second };
        ResponseTemplate::new(*code).set_body_string(body.clone())
    }
}

#[tokio::test]
async fn upload_file_from_path_streams_and_reuses_upload_server_on_429() {
    let server = MockServer::start().await;
    let upload_url = format!("{}/upload/01", server.uri());

    // /upload/server MUST be called only ONCE
    Mock::given(method("GET"))
        .and(path("/upload/server"))
        .respond_with(ResponseTemplate::new(200).set_body_string(format!(
            r#"{{"msg":"OK","server_time":"2027-01-01 00:00:00","status":200,"result":"{upload_url}"}}"#
        )))
        .expect(1)
        .mount(&server)
        .await;

    let upload_calls = Arc::new(AtomicUsize::new(0));
    Mock::given(method("POST"))
        .and(path("/upload/01"))
        .respond_with(SequenceResponder {
            calls: upload_calls.clone(),
            first: (429, r#"{"msg":"Too Many","status":429}"#.into()),
            second: (200, fixture("upload_local_file.json")),
        })
        .expect(2)
        .mount(&server)
        .await;

    let tmp_path = std::env::temp_dir().join("doodstream_rust_sdk_test_upload.mp4");
    fs::write(&tmp_path, b"fake-video-content-123456").unwrap();

    let res = client_for(&server, 2)
        .upload()
        .upload_file_from_path(&tmp_path, Some("77"))
        .await
        .expect("upload from path");
    let _ = fs::remove_file(&tmp_path);

    assert_eq!(res.len(), 1);
    assert_eq!(res[0].file_code, "xxx");
    assert_eq!(res[0].size, 123_456);
    assert_eq!(res[0].protected_download, "https://dood.to/d/zzz");
    assert_eq!(upload_calls.load(Ordering::SeqCst), 2);
    server.verify().await;

    let reqs = server.received_requests().await.unwrap();
    let post = reqs.iter().find(|r| r.method.as_str() == "POST").unwrap();
    assert_eq!(post.url.query(), Some(TEST_KEY));
    let body_str = String::from_utf8_lossy(&post.body);
    assert!(body_str.contains("name=\"api_key\""));
    assert!(body_str.contains("name=\"fld_id\""));
    assert!(body_str.contains("77"));
    assert!(body_str.contains("fake-video-content-123456"));
}

#[tokio::test]
async fn non_replayable_stream_never_retries_on_429_or_307_redirect() {
    let server = MockServer::start().await;
    let upload_url = format!("{}/upload/stream", server.uri());

    // 429 on non-replayable stream MUST NOT retry
    Mock::given(method("POST"))
        .and(path("/upload/stream"))
        .respond_with(ResponseTemplate::new(429).set_body_string(r#"{"msg":"Slow","status":429}"#))
        .expect(1)
        .mount(&server)
        .await;

    let s = Box::pin(stream::iter(vec![
        Ok(Vec::from("chunk-1-")),
        Ok(Vec::from("chunk-2")),
    ]));
    let err = client_for(&server, 3)
        .upload()
        .upload_to_server_stream(&upload_url, "clip.mp4", s, Some("video/mp4"), None)
        .await
        .unwrap_err();
    assert!(matches!(err, DoodStreamError::RateLimit { status: 429, .. }));
    server.verify().await;

    // 307 redirect on non-replayable POST MUST NOT be followed
    server.reset().await;
    Mock::given(method("POST"))
        .and(path("/upload/stream"))
        .respond_with(
            ResponseTemplate::new(307)
                .insert_header("Location", format!("{}/redirected", server.uri()))
                .set_body_string("Temporary Redirect"),
        )
        .expect(1)
        .mount(&server)
        .await;
    Mock::given(method("POST"))
        .and(path("/redirected"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("upload_local_file.json")))
        .expect(0)
        .mount(&server)
        .await;

    let s = Box::pin(stream::iter(vec![Ok(Vec::from("one-shot"))]));
    let err = client_for(&server, 3)
        .upload()
        .upload_to_server_stream(&upload_url, "clip.mp4", s, None, None)
        .await
        .unwrap_err();
    assert_eq!(err.status(), Some(StatusCode::TEMPORARY_REDIRECT.as_u16()));
    server.verify().await;
}

#[tokio::test]
async fn replayable_factory_retries_api_429_and_never_retries_503() {
    let server = MockServer::start().await;
    let upload_url = format!("{}/upload/replay", server.uri());

    // API-level 429 inside HTTP 200 retries replayable factory
    let factory_calls = Arc::new(AtomicUsize::new(0));
    let fc = factory_calls.clone();
    let factory: ReplayableStreamFactory = Arc::new(move || {
        fc.fetch_add(1, Ordering::SeqCst);
        Box::pin(async move {
            let s: doodstream_sdk::ByteStream =
                Box::pin(stream::iter(vec![Ok(Vec::from("replay-payload"))]));
            Ok((s, Some(14)))
        })
    });

    Mock::given(method("POST"))
        .and(path("/upload/replay"))
        .respond_with(SequenceResponder {
            calls: Arc::new(AtomicUsize::new(0)),
            first: (200, r#"{"msg":"Too Many","status":"429"}"#.into()),
            second: (200, fixture("upload_local_file.json")),
        })
        .expect(2)
        .mount(&server)
        .await;

    let res = client_for(&server, 2)
        .upload()
        .upload_to_server_replayable(&upload_url, "r.mp4", factory.clone(), None, None)
        .await
        .expect("replayable ok");
    assert_eq!(res[0].file_code, "xxx");
    assert_eq!(factory_calls.load(Ordering::SeqCst), 2);
    server.verify().await;

    // 503 MUST NOT retry even on replayable POST
    server.reset().await;
    Mock::given(method("POST"))
        .and(path("/upload/replay"))
        .respond_with(ResponseTemplate::new(503).set_body_string("Down"))
        .expect(1)
        .mount(&server)
        .await;
    let err = client_for(&server, 2)
        .upload()
        .upload_to_server_replayable(&upload_url, "r.mp4", factory, None, None)
        .await
        .unwrap_err();
    assert!(matches!(err, DoodStreamError::Api { status: 503, .. }));
    server.verify().await;
}

#[tokio::test]
async fn multipart_sanitization_and_cdn_html_502_fixture() {
    let server = MockServer::start().await;
    let upload_url = format!("{}/upload/sanitize", server.uri());

    // 1. Filename escaping (\ before ") and CR/LF stripping, Content-Type & form value sanitization
    Mock::given(method("POST"))
        .and(path("/upload/sanitize"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("upload_local_file.json")))
        .mount(&server)
        .await;

    // Rejected: CRLF-injected Content-Type remainder is not a valid MIME type
    let bad_stream = Box::pin(stream::iter(vec![Ok(Vec::from("data"))]));
    let ct_err = client_for(&server, 0)
        .upload()
        .upload_to_server_stream(
            &upload_url,
            "v.mp4",
            bad_stream,
            Some("video/mp4\r\nX-Evil: 1"),
            None,
        )
        .await
        .unwrap_err();
    assert!(matches!(ct_err, DoodStreamError::Validation { ref param, .. } if param == "content_type"));

    let s = Box::pin(stream::iter(vec![Ok(Vec::from("data"))]));
    let _ = client_for(&server, 0)
        .upload()
        .upload_to_server_stream(
            &upload_url,
            "a\\b\"c\r\n.mp4",
            s,
            Some("video/mp4\r\n"),
            Some("99\r\nX-Fld: 2"),
        )
        .await
        .expect("sanitized upload");

    let reqs = server.received_requests().await.unwrap();
    let body = String::from_utf8_lossy(&reqs[0].body);
    assert!(
        body.contains(r#"filename="a\\b\"c.mp4""#),
        "unexpected Content-Disposition filename in body: {body}"
    );
    assert!(
        body.contains("Content-Type: video/mp4\r\n"),
        "expected sanitized Content-Type in body: {body}"
    );
    assert!(!body.contains("\r\nX-Evil:"), "CRLF header injection in Content-Type: {body}");
    assert!(!body.contains("\r\nX-Fld:"), "CRLF injection in fld_id: {body}");

    // 2. upload_cdn_html_error.txt (502 HTML from CDN)
    server.reset().await;
    Mock::given(method("POST"))
        .and(path("/upload/sanitize"))
        .respond_with(
            ResponseTemplate::new(502).set_body_string(fixture("upload_cdn_html_error.txt")),
        )
        .mount(&server)
        .await;

    let s = Box::pin(stream::iter(vec![Ok(Vec::from("data"))]));
    let err = client_for(&server, 0)
        .upload()
        .upload_to_server_stream(&upload_url, "v.mp4", s, None, None)
        .await
        .unwrap_err();
    match err {
        DoodStreamError::Api {
            status, snippet, ..
        } => {
            assert_eq!(status, 502);
            assert!(snippet.unwrap_or_default().contains("502 Bad Gateway"));
        }
        other => panic!("expected Api 502, got {other:?}"),
    }
}

#[cfg(unix)]
#[tokio::test]
async fn upload_file_from_path_streams_fifo_without_truncating_to_zero() {
    let server = MockServer::start().await;
    let upload_url = format!("{}/upload/fifo", server.uri());

    Mock::given(method("GET"))
        .and(path("/upload/server"))
        .respond_with(ResponseTemplate::new(200).set_body_string(format!(
            r#"{{"msg":"OK","server_time":"2027-01-01 00:00:00","status":200,"result":"{upload_url}"}}"#
        )))
        .expect(1)
        .mount(&server)
        .await;

    Mock::given(method("POST"))
        .and(path("/upload/fifo"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("upload_local_file.json")))
        .expect(1)
        .mount(&server)
        .await;

    let fifo_path = std::env::temp_dir().join(format!(
        "doodstream_rust_sdk_fifo_{}",
        std::process::id()
    ));
    let _ = fs::remove_file(&fifo_path);
    let status = std::process::Command::new("mkfifo")
        .arg(&fifo_path)
        .status()
        .expect("mkfifo");
    assert!(status.success(), "mkfifo failed");

    let writer_path = fifo_path.clone();
    let payload = b"fifo-stream-bytes-not-truncated";
    let writer = tokio::spawn(async move {
        use tokio::io::AsyncWriteExt;
        let mut f = tokio::fs::OpenOptions::new()
            .write(true)
            .open(&writer_path)
            .await
            .expect("open fifo for write");
        f.write_all(payload).await.expect("write fifo");
        f.flush().await.expect("flush fifo");
    });

    let res = client_for(&server, 0)
        .upload()
        .upload_file_from_path(&fifo_path, None)
        .await
        .expect("upload fifo");
    writer.await.expect("writer task");
    let _ = fs::remove_file(&fifo_path);

    assert_eq!(res.len(), 1);
    let reqs = server.received_requests().await.unwrap();
    let post = reqs.iter().find(|r| r.method.as_str() == "POST").unwrap();
    let body_str = String::from_utf8_lossy(&post.body);
    assert!(
        body_str.contains("fifo-stream-bytes-not-truncated"),
        "FIFO payload was truncated or missing: {body_str}"
    );
    server.verify().await;
}
