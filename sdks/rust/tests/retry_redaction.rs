use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use doodstream_sdk::infrastructure::redact::{create_snippet, redact_api_key};
use doodstream_sdk::infrastructure::retry_transport::{parse_retry_after, RetryTransport};
use doodstream_sdk::{
    BoxFuture, DoodStreamClient, DoodStreamConfig, DoodStreamError, HttpResponse, HttpTransport,
    MultipartFilePart, RateLimiter, RemoteUploadActionOptions, RetryPolicy,
};
use wiremock::matchers::{method, path};
use wiremock::{Mock, MockServer, ResponseTemplate};

const SECRET: &str = "SUPER_SECRET_KEY_XYZ_987";

fn fast_retry_policy(max_retries: u32) -> RetryPolicy {
    RetryPolicy {
        max_retries,
        base_delay: Duration::from_millis(1),
        max_delay: Duration::from_millis(5),
        max_retry_after: Duration::from_secs(60),
        jitter: 0.0,
    }
}

fn client_for(server: &MockServer, max_retries: u32) -> DoodStreamClient {
    let cfg = DoodStreamConfig::new(SECRET)
        .base_url(server.uri())
        .retry_policy(fast_retry_policy(max_retries));
    DoodStreamClient::from_config(cfg).expect("client")
}

#[derive(Debug)]
struct CountingLimiter {
    calls: Arc<AtomicUsize>,
}

impl RateLimiter for CountingLimiter {
    fn acquire(&self) -> BoxFuture<'_, Result<(), DoodStreamError>> {
        self.calls.fetch_add(1, Ordering::SeqCst);
        Box::pin(async { Ok(()) })
    }
}

#[derive(Debug)]
struct StubTransport {
    calls: Arc<AtomicUsize>,
    statuses: Vec<(u16, String)>,
}

impl HttpTransport for StubTransport {
    fn get<'a>(
        &'a self,
        _path: &'a str,
        _query: &'a [(String, String)],
        _idempotent: bool,
    ) -> BoxFuture<'a, Result<HttpResponse, DoodStreamError>> {
        let idx = self.calls.fetch_add(1, Ordering::SeqCst);
        let (status, body) = self
            .statuses
            .get(idx)
            .cloned()
            .unwrap_or_else(|| self.statuses.last().cloned().unwrap());
        Box::pin(async move {
            Ok(HttpResponse {
                status,
                body: body.into_bytes(),
                retry_after: None,
            })
        })
    }

    fn post_multipart<'a>(
        &'a self,
        _absolute_url: &'a str,
        _fields: &'a [(String, String)],
        _file_part: MultipartFilePart,
    ) -> BoxFuture<'a, Result<HttpResponse, DoodStreamError>> {
        Box::pin(async {
            Err(DoodStreamError::Api {
                status: 500,
                message: "unused".into(),
                server_time: None,
                snippet: None,
            })
        })
    }
}

#[tokio::test]
async fn retry_matrix_13_reads_retry_5xx_and_7_mutations_do_not() {
    let server = MockServer::start().await;

    // 13 idempotent read GETs MUST retry 503
    let reads = [
        "/account/info",
        "/account/stats",
        "/dmca/list",
        "/upload/server",
        "/urlupload/list",
        "/urlupload/status",
        "/urlupload/slots",
        "/folder/list",
        "/file/list",
        "/file/check",
        "/file/info",
        "/file/image",
        "/search/videos",
    ];
    for p in reads {
        server.reset().await;
        Mock::given(method("GET"))
            .and(path(p))
            .respond_with(ResponseTemplate::new(503).set_body_string("Service Unavailable"))
            .expect(3) // 1 initial + 2 retries
            .mount(&server)
            .await;

        let c = client_for(&server, 2);
        let res = match p {
            "/account/info" => c.account().get_info().await.map(|_| ()),
            "/account/stats" => c.account().get_stats(None).await.map(|_| ()),
            "/dmca/list" => c.account().get_dmca_list(None).await.map(|_| ()),
            "/upload/server" => c.upload().get_upload_server().await.map(|_| ()),
            "/urlupload/list" => c.remote_upload().list().await.map(|_| ()),
            "/urlupload/status" => c.remote_upload().get_status("abc").await.map(|_| ()),
            "/urlupload/slots" => c.remote_upload().get_slots().await.map(|_| ()),
            "/folder/list" => c.folders().list(None).await.map(|_| ()),
            "/file/list" => c.files().list(None).await.map(|_| ()),
            "/file/check" => c.files().check_status(&["abc"]).await.map(|_| ()),
            "/file/info" => c.files().get_info(&["abc"]).await.map(|_| ()),
            "/file/image" => c.files().get_images(&["abc"]).await.map(|_| ()),
            "/search/videos" => c.files().search("term").await.map(|_| ()),
            _ => unreachable!(),
        };
        assert!(res.is_err(), "expected error for {p}");
        server.verify().await;
    }

    // 7 mutating GETs MUST NOT retry 503
    let mutations = [
        "/folder/create",
        "/folder/rename",
        "/file/rename",
        "/file/move",
        "/file/clone",
        "/upload/url",
        "/urlupload/actions",
    ];
    for p in mutations {
        server.reset().await;
        Mock::given(method("GET"))
            .and(path(p))
            .respond_with(ResponseTemplate::new(503).set_body_string("Service Unavailable"))
            .expect(1) // NO retry on 5xx!
            .mount(&server)
            .await;

        let c = client_for(&server, 2);
        let res = match p {
            "/folder/create" => c.folders().create("x", None).await.map(|_| ()),
            "/folder/rename" => c.folders().rename("1", "y").await.map(|_| ()),
            "/file/rename" => c.files().rename("abc", "t").await.map(|_| ()),
            "/file/move" => c.files().move_file("abc", "0").await.map(|_| ()),
            "/file/clone" => c.upload().clone_file("abc", None).await.map(|_| ()),
            "/upload/url" => c
                .remote_upload()
                .add("https://example.com/v.mp4", None)
                .await
                .map(|_| ()),
            "/urlupload/actions" => c
                .remote_upload()
                .perform_actions(RemoteUploadActionOptions {
                    restart_errors: true,
                    ..Default::default()
                })
                .await
                .map(|_| ()),
            _ => unreachable!(),
        };
        assert!(res.is_err(), "expected error for {p}");
        server.verify().await;
    }

    // Mutating GET MUST retry HTTP 429 AND non-2xx envelope status == 429
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/folder/create"))
        .respond_with(
            ResponseTemplate::new(500).set_body_string(r#"{"msg":"Too Many","status":"429"}"#),
        )
        .expect(2) // 1 initial + 1 retry
        .mount(&server)
        .await;
    let c = client_for(&server, 1);
    let err = c.folders().create("x", None).await.unwrap_err();
    assert!(matches!(err, DoodStreamError::RateLimit { status: 429, .. }));
    server.verify().await;
}

#[tokio::test]
async fn rate_limiter_runs_inside_retry_transport_for_custom_transport_once_per_attempt() {
    let limiter_calls = Arc::new(AtomicUsize::new(0));
    let transport_calls = Arc::new(AtomicUsize::new(0));

    let inner = Arc::new(StubTransport {
        calls: transport_calls.clone(),
        statuses: vec![
            (429, r#"{"msg":"limit","status":429}"#.into()),
            (
                200,
                r#"{"msg":"OK","status":200,"result":{"email":"a@b.c","balance":"0","storage_used":"0","storage_left":1,"premim_expire":""}}"#.into(),
            ),
        ],
    });

    let cfg = DoodStreamConfig::new(SECRET)
        .retry_policy(fast_retry_policy(2))
        .rate_limiter(Arc::new(CountingLimiter {
            calls: limiter_calls.clone(),
        }))
        .transport(inner);

    let client = DoodStreamClient::from_config(cfg).expect("client");
    let info = client.account().get_info().await.expect("ok after retry");
    assert_eq!(info.email, "a@b.c");
    assert_eq!(transport_calls.load(Ordering::SeqCst), 2);
    assert_eq!(limiter_calls.load(Ordering::SeqCst), 2);
}

#[test]
fn retry_after_guards_nan_inf_negative_overflow_and_http_date() {
    let max = Duration::from_secs(60);
    assert_eq!(parse_retry_after("NaN", max), None);
    assert_eq!(parse_retry_after("inf", max), None);
    assert_eq!(parse_retry_after("-inf", max), None);
    assert_eq!(parse_retry_after("Infinity", max), None);
    assert_eq!(parse_retry_after("-5", max), None);
    assert_eq!(parse_retry_after("0", max), Some(Duration::ZERO));
    assert_eq!(parse_retry_after("2.5", max), Some(Duration::from_millis(2500)));
    assert_eq!(parse_retry_after("60", max), Some(max));
    assert_eq!(parse_retry_after("999999999999999999999999999999", max), Some(max));
    assert_eq!(parse_retry_after("1e308", max), Some(max));

    // Past HTTP-date clamps to zero
    assert_eq!(
        parse_retry_after("Wed, 21 Oct 2015 07:28:00 GMT", max),
        Some(Duration::ZERO)
    );
    // Sanity check future year parses and clamps to max
    let now_secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_secs();
    assert!(now_secs > 1_700_000_000);
    assert_eq!(
        parse_retry_after("Fri, 01 Jan 2099 00:00:00 GMT", max),
        Some(max)
    );
    // Non-ASCII month names must not panic on UTF-8 char boundaries
    assert_eq!(parse_retry_after("Wed, 21 aéb 2015 07:28:00 GMT", max), None);
    assert_eq!(parse_retry_after("Wed, 21 éé 2015 07:28:00 GMT", max), None);
}

#[tokio::test]
async fn rate_limit_error_honors_configured_max_retry_after() {
    let server = MockServer::start().await;

    Mock::given(method("GET"))
        .and(path("/account/info"))
        .respond_with(
            ResponseTemplate::new(429)
                .insert_header("Retry-After", "120")
                .set_body_string(r#"{"msg":"Too Many","status":429}"#),
        )
        .mount(&server)
        .await;

    // Configured cap ABOVE 60s (180s) must preserve Retry-After: 120 without clamping to 60s
    let cfg_high = DoodStreamConfig::new(SECRET)
        .base_url(server.uri())
        .retry_policy(RetryPolicy {
            max_retries: 0,
            max_retry_after: Duration::from_secs(180),
            ..fast_retry_policy(0)
        });
    let err = DoodStreamClient::from_config(cfg_high)
        .expect("client")
        .account()
        .get_info()
        .await
        .unwrap_err();
    assert_eq!(err.retry_after(), Some(Duration::from_secs(120)));

    // Configured cap BELOW 60s (5s) must clamp Retry-After: 120 to 5s
    let cfg_low = DoodStreamConfig::new(SECRET)
        .base_url(server.uri())
        .retry_policy(RetryPolicy {
            max_retries: 0,
            max_retry_after: Duration::from_secs(5),
            ..fast_retry_policy(0)
        });
    let err = DoodStreamClient::from_config(cfg_low)
        .expect("client")
        .account()
        .get_info()
        .await
        .unwrap_err();
    assert_eq!(err.retry_after(), Some(Duration::from_secs(5)));
}

#[test]
fn redaction_covers_debug_query_bare_json_and_snippet_order() {
    let raw = format!(
        r#"url=https://a.test/api?key={SECRET}&page=1 bare=https://up.test/01?{SECRET}&x=2 json={{"api_key":"{SECRET}","key":"other_secret","ok":true}}"#
    );
    let redacted = redact_api_key(&raw, SECRET);
    assert!(!redacted.contains(SECRET), "leaked SECRET: {redacted}");
    assert!(!redacted.contains("other_secret"), "leaked other_secret: {redacted}");
    assert!(redacted.contains("?key=[REDACTED]&page=1"), "bad query: {redacted}");
    assert!(redacted.contains("?[REDACTED]&x=2"), "bad bare: {redacted}");
    assert!(
        redacted.contains(r#""api_key":"[REDACTED]","key":"[REDACTED]","ok":true"#),
        "bad json: {redacted}"
    );

    // Snippet redacts BEFORE truncation (key sits across truncation boundary)
    let prefix = "x".repeat(295);
    let body = format!("{prefix}{SECRET}tail");
    let snip = create_snippet(body.as_bytes(), SECRET, 300);
    assert!(!snip.contains(&SECRET[..8]), "partial key leaked in snippet: {snip}");

    // Debug impls redact api_key everywhere
    let cfg = DoodStreamConfig::new(SECRET);
    assert!(!format!("{cfg:?}").contains(SECRET));

    let inner = Arc::new(StubTransport {
        calls: Arc::new(AtomicUsize::new(0)),
        statuses: vec![(200, "{}".into())],
    });
    let rt = RetryTransport::new(inner, fast_retry_policy(1), None, SECRET.to_string(), None);
    assert!(!format!("{rt:?}").contains(SECRET));

    let client = DoodStreamClient::from_config(cfg).expect("client");
    assert!(!format!("{client:?}").contains(SECRET));
    assert!(!format!("{:?}", client.account()).contains(SECRET));
    assert!(!format!("{:?}", client.upload()).contains(SECRET));
    assert!(!format!("{:?}", client.remote_upload()).contains(SECRET));
    assert!(!format!("{:?}", client.folders()).contains(SECRET));
    assert!(!format!("{:?}", client.files()).contains(SECRET));
}

#[tokio::test]
async fn network_error_strips_url_and_redacts_api_key() {
    // Bind and immediately drop a TCP listener so the port refuses connections reliably.
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    drop(listener);

    let cfg = DoodStreamConfig::new(SECRET)
        .base_url(format!("http://{addr}"))
        .timeout(Duration::from_secs(2))
        .retry_policy(fast_retry_policy(0));
    let client = DoodStreamClient::from_config(cfg).expect("client");
    let err = client.account().get_info().await.unwrap_err();
    assert!(matches!(err, DoodStreamError::Network { .. }), "got {err:?}");
    let combined = format!("{err} | {err:?}");
    assert!(!combined.contains(SECRET), "network error leaked key: {combined}");
    assert!(!combined.contains("?key="), "network error leaked query: {combined}");
}
