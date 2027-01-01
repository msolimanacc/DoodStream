use std::fs;
use std::path::PathBuf;
use std::time::Duration;

use doodstream_sdk::{
    AccountStatsOptions, AddRemoteUploadOptions, DmcaListOptions, DoodStreamClient,
    DoodStreamConfig, DoodStreamError, FileListOptions, FolderListOptions,
    RemoteUploadActionOptions, RetryPolicy,
};
use wiremock::matchers::{method, path, query_param};
use wiremock::{Mock, MockServer, ResponseTemplate};

const TEST_KEY: &str = "secret_api_key_contract_123";

fn fixture(name: &str) -> String {
    let p = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../spec/fixtures")
        .join(name);
    fs::read_to_string(&p).unwrap_or_else(|e| panic!("failed to read fixture {}: {}", p.display(), e))
}

fn client_for(server: &MockServer) -> DoodStreamClient {
    let cfg = DoodStreamConfig::new(TEST_KEY)
        .base_url(server.uri())
        .retry_policy(RetryPolicy {
            max_retries: 0,
            base_delay: Duration::from_millis(1),
            max_delay: Duration::from_millis(10),
            max_retry_after: Duration::from_secs(5),
            jitter: 0.0,
        });
    DoodStreamClient::from_config(cfg).expect("client init")
}

#[tokio::test]
async fn account_info_happy_and_quirks() {
    let server = MockServer::start().await;

    // 1. account_info.json
    Mock::given(method("GET"))
        .and(path("/account/info"))
        .and(query_param("key", TEST_KEY))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("account_info.json")))
        .expect(1)
        .mount(&server)
        .await;

    let info = client_for(&server).account().get_info().await.expect("info");
    assert_eq!(info.email, "email@test.com");
    assert_eq!(info.balance, "0.00000");
    assert_eq!(info.storage_used, 24_186_265);
    assert_eq!(info.storage_left, Some(128_824_832_615));
    assert!(!info.is_storage_unlimited);
    assert_eq!(info.premium_expire.as_deref(), Some("2025-10-24 21:00:00"));

    // 2. account_info_premium_typo_and_string_storage.json
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/account/info"))
        .respond_with(
            ResponseTemplate::new(200)
                .set_body_string(fixture("account_info_premium_typo_and_string_storage.json")),
        )
        .mount(&server)
        .await;

    let info = client_for(&server).account().get_info().await.expect("info typo");
    assert_eq!(info.storage_left, Some(128_824_832_615));
    assert!(!info.is_storage_unlimited);
    assert_eq!(info.premium_expire.as_deref(), Some("2025-10-24 21:00:00"));

    // 3. account_info_unlimited_storage.json
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/account/info"))
        .respond_with(
            ResponseTemplate::new(200).set_body_string(fixture("account_info_unlimited_storage.json")),
        )
        .mount(&server)
        .await;

    let info = client_for(&server).account().get_info().await.expect("unlimited");
    assert_eq!(info.balance, "12.50000");
    assert_eq!(info.storage_left, None);
    assert!(info.is_storage_unlimited);
    assert_eq!(info.premium_expire.as_deref(), Some("2027-12-31 23:59:59"));

    // 4. premim_expire: "" falls back to premium_expire
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/account/info"))
        .respond_with(ResponseTemplate::new(200).set_body_string(
            r#"{
                "msg": "OK",
                "server_time": "2027-01-01 00:00:00",
                "status": 200,
                "result": {
                    "email": "a@b.com",
                    "balance": "1.00000",
                    "storage_used": "10",
                    "storage_left": 50,
                    "premim_expire": "",
                    "premium_expire": "2028-05-01 12:00:00"
                }
            }"#,
        ))
        .mount(&server)
        .await;

    let info = client_for(&server).account().get_info().await.expect("fallback");
    assert_eq!(info.premium_expire.as_deref(), Some("2028-05-01 12:00:00"));
}

#[tokio::test]
async fn account_stats_and_dmca_fixtures() {
    let server = MockServer::start().await;

    // 4. account_stats.json
    Mock::given(method("GET"))
        .and(path("/account/stats"))
        .and(query_param("key", TEST_KEY))
        .and(query_param("last", "7"))
        .and(query_param("from_date", "2017-08-11"))
        .and(query_param("to_date", "2017-08-12"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("account_stats.json")))
        .mount(&server)
        .await;

    let stats = client_for(&server)
        .account()
        .get_stats(Some(AccountStatsOptions {
            last: Some(7),
            from_date: Some("2017-08-11".into()),
            to_date: Some("2017-08-12".into()),
        }))
        .await
        .expect("stats");
    assert_eq!(stats.len(), 2);
    assert_eq!(stats[0].profit_views, "0.00000");
    assert_eq!(stats[0].downloads, 0);
    assert_eq!(stats[0].views, 0);
    assert_eq!(stats[0].day, "2017-08-11");
    assert_eq!(stats[1].day, "2017-08-12");

    // 5. account_stats_empty_object.json
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/account/stats"))
        .respond_with(
            ResponseTemplate::new(200).set_body_string(fixture("account_stats_empty_object.json")),
        )
        .mount(&server)
        .await;

    let empty = client_for(&server).account().get_stats(None).await.expect("empty stats");
    assert!(empty.is_empty());

    // Strict shape: non-empty object rejected
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/account/stats"))
        .respond_with(
            ResponseTemplate::new(200)
                .set_body_string(r#"{"msg":"OK","status":200,"result":{"unexpected":1}}"#),
        )
        .mount(&server)
        .await;
    let err = client_for(&server).account().get_stats(None).await.unwrap_err();
    assert!(matches!(err, DoodStreamError::Api { status: 200, .. }));

    // 6. dmca_list.json
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/dmca/list"))
        .and(query_param("per_page", "20"))
        .and(query_param("page", "1"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("dmca_list.json")))
        .mount(&server)
        .await;

    let dmca = client_for(&server)
        .account()
        .get_dmca_list(Some(DmcaListOptions {
            per_page: Some(20),
            page: Some(1),
        }))
        .await
        .expect("dmca");
    assert_eq!(dmca.len(), 1);
    assert_eq!(dmca[0].file_code, "xxx");
    assert_eq!(dmca[0].fld_id, "0");
    assert_eq!(dmca[0].protected_download, "yyy");
    assert_eq!(dmca[0].protected_embed, "zzz");
}

#[tokio::test]
async fn upload_server_clone_and_remote_upload_fixtures() {
    let server = MockServer::start().await;

    // 7. upload_server.json
    Mock::given(method("GET"))
        .and(path("/upload/server"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("upload_server.json")))
        .mount(&server)
        .await;
    let srv = client_for(&server).upload().get_upload_server().await.expect("upload server");
    assert_eq!(srv.url, "https://xxx.cloudatacdn.com/upload/01");

    // 8. file_clone.json
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/file/clone"))
        .and(query_param("file_code", "xxx"))
        .and(query_param("fld_id", "42"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("file_clone.json")))
        .mount(&server)
        .await;
    let cloned = client_for(&server).upload().clone_file("xxx", Some("42")).await.expect("clone");
    assert_eq!(cloned.file_code, "xxx");
    assert_eq!(cloned.protected_download, "https://dood.la/d/yyy");

    // 9. remote_upload_add.json
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/upload/url"))
        .and(query_param("url", "https://example.com/v.mp4"))
        .and(query_param("fld_id", "9"))
        .and(query_param("new_title", "My Video"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("remote_upload_add.json")))
        .mount(&server)
        .await;
    let added = client_for(&server)
        .remote_upload()
        .add(
            "https://example.com/v.mp4",
            Some(AddRemoteUploadOptions {
                fld_id: Some("9".into()),
                new_title: Some("My Video".into()),
            }),
        )
        .await
        .expect("remote add");
    assert_eq!(added.file_code, "98zukoh5jqiw");
    assert_eq!(added.total_slots, 100);
    assert_eq!(added.used_slots, 0);

    // 10. remote_upload_list.json
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/urlupload/list"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("remote_upload_list.json")))
        .mount(&server)
        .await;
    let list = client_for(&server).remote_upload().list().await.expect("remote list");
    assert_eq!(list.len(), 1);
    assert_eq!(list[0].file_code, "98zukoh5jqiw");
    assert_eq!(list[0].fld_id, "0");
    assert_eq!(list[0].bytes_total, 0);

    // 11. remote_upload_status.json
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/urlupload/status"))
        .and(query_param("file_code", "hjsnr087johj"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("remote_upload_status.json")))
        .mount(&server)
        .await;
    let status = client_for(&server)
        .remote_upload()
        .get_status("hjsnr087johj")
        .await
        .expect("remote status");
    assert_eq!(status[0].file_code, "hjsnr087johj");

    // 12. remote_upload_slots.json
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/urlupload/slots"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("remote_upload_slots.json")))
        .mount(&server)
        .await;
    let slots = client_for(&server).remote_upload().get_slots().await.expect("slots");
    assert_eq!(slots.total_slots, 100);
    assert_eq!(slots.used_slots, 10);

    // 13. remote_upload_actions.json (all helpers)
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/urlupload/actions"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("remote_upload_actions.json")))
        .mount(&server)
        .await;
    let r = client_for(&server).remote_upload().restart_errors().await.expect("restart");
    assert_eq!(r.msg, "Errors restarted");
    assert_eq!(r.status, 200);
    assert_eq!(r.server_time.as_deref(), Some("2017-08-11 04:30:07"));
    let _ = client_for(&server).remote_upload().clear_errors().await.expect("clear errors");
    let _ = client_for(&server).remote_upload().clear_all().await.expect("clear all");
    let _ = client_for(&server).remote_upload().delete_transfer("abc").await.expect("delete");
    let err = client_for(&server)
        .remote_upload()
        .perform_actions(RemoteUploadActionOptions::default())
        .await
        .unwrap_err();
    assert!(matches!(err, DoodStreamError::Validation { .. }));
}

#[tokio::test]
async fn folders_and_files_all_fixtures() {
    let server = MockServer::start().await;

    // 14. folder_create.json
    Mock::given(method("GET"))
        .and(path("/folder/create"))
        .and(query_param("name", "Docs"))
        .and(query_param("parent_id", "0"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("folder_create.json")))
        .mount(&server)
        .await;
    let created = client_for(&server).folders().create("Docs", Some("0")).await.expect("folder create");
    assert_eq!(created.fld_id, "1234567");

    // 15. folder_rename.json & 16. folder_rename_string_true.json
    for fx in ["folder_rename.json", "folder_rename_string_true.json"] {
        server.reset().await;
        Mock::given(method("GET"))
            .and(path("/folder/rename"))
            .and(query_param("fld_id", "123"))
            .and(query_param("name", "New"))
            .respond_with(ResponseTemplate::new(200).set_body_string(fixture(fx)))
            .mount(&server)
            .await;
        assert!(client_for(&server).folders().rename("123", "New").await.expect(fx));
    }

    // 17. folder_list.json
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/folder/list"))
        .and(query_param("fld_id", "0"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("folder_list.json")))
        .mount(&server)
        .await;
    let fc = client_for(&server).folders().list(None).await.expect("folder list");
    assert_eq!(fc.folders.len(), 1);
    assert_eq!(fc.folders[0].fld_id, "123");
    assert_eq!(fc.files.len(), 1);
    assert!(fc.files[0].is_public);
    assert!(fc.files[0].can_play);
    assert_eq!(fc.files[0].length, 1234);

    // 18. folder_list_only_folders_missing_files.json
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/folder/list"))
        .and(query_param("fld_id", "123"))
        .and(query_param("only_folders", "1"))
        .respond_with(
            ResponseTemplate::new(200)
                .set_body_string(fixture("folder_list_only_folders_missing_files.json")),
        )
        .mount(&server)
        .await;
    let fc = client_for(&server)
        .folders()
        .list(Some(FolderListOptions {
            fld_id: Some("123".into()),
            only_folders: true,
        }))
        .await
        .expect("only folders");
    assert_eq!(fc.folders.len(), 1);
    assert!(fc.files.is_empty());

    // 19. file_list.json
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/file/list"))
        .and(query_param("page", "1"))
        .and(query_param("per_page", "200"))
        .and(query_param("created", "2024-02-29 12:30:00"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("file_list.json")))
        .mount(&server)
        .await;
    let page = client_for(&server)
        .files()
        .list(Some(FileListOptions {
            page: Some(1),
            per_page: Some(200),
            fld_id: None,
            created_timestamp: Some("2024-02-29 12:30:00".into()),
            created_minutes_ago: None,
        }))
        .await
        .expect("file list");
    assert_eq!(page.total_pages, 1);
    assert_eq!(page.results_total, 1);
    assert_eq!(page.results, 1);
    assert_eq!(page.files.len(), 1);

    // 20. file_list_public_field.json
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/file/list"))
        .and(query_param("created", "0"))
        .respond_with(
            ResponseTemplate::new(200).set_body_string(fixture("file_list_public_field.json")),
        )
        .mount(&server)
        .await;
    let page = client_for(&server)
        .files()
        .list(Some(FileListOptions {
            created_minutes_ago: Some(0),
            ..Default::default()
        }))
        .await
        .expect("public field");
    assert!(page.files[0].is_public);
    assert!(!page.files[1].is_public);
    assert!(!page.files[1].can_play);

    // 21. file_check.json
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/file/check"))
        .and(query_param("file_code", "xxx,yyy"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("file_check.json")))
        .mount(&server)
        .await;
    let checked = client_for(&server).files().check_status(&["xxx", "yyy"]).await.expect("check");
    assert_eq!(checked[0].file_code, "xxx");
    assert_eq!(checked[0].status, "Active");

    // 22. file_info.json
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/file/info"))
        .and(query_param("file_code", "xxx"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("file_info.json")))
        .mount(&server)
        .await;
    let infos = client_for(&server).files().get_info(&["xxx"]).await.expect("file info");
    assert_eq!(infos[0].file_code, "xxx");
    assert_eq!(infos[0].last_view, None);
    assert_eq!(infos[0].protected_download, "/d/zzz");

    // 23. file_image.json
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/file/image"))
        .and(query_param("file_code", "xxx"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("file_image.json")))
        .mount(&server)
        .await;
    let imgs = client_for(&server).files().get_images(&["xxx"]).await.expect("images");
    assert_eq!(imgs[0].file_code, "xxx");
    assert_eq!(imgs[0].thumb_img, "https://img.doodcdn.io/thumbnails/xxx.jpg");

    // 24. file_rename.json
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/file/rename"))
        .and(query_param("file_code", "xxx"))
        .and(query_param("title", "New Title"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("file_rename.json")))
        .mount(&server)
        .await;
    assert!(client_for(&server).files().rename("xxx", "New Title").await.expect("rename"));

    // 25. file_move.json
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/file/move"))
        .and(query_param("file_code", "xxx"))
        .and(query_param("fld_id", "0"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("file_move.json")))
        .mount(&server)
        .await;
    assert!(client_for(&server).files().move_file("xxx", "0").await.expect("move"));

    // 26. search_videos.json, 27. search_videos_live_array.json, 28. search_videos_doc_string_true.json
    for fx in ["search_videos.json", "search_videos_live_array.json"] {
        server.reset().await;
        Mock::given(method("GET"))
            .and(path("/search/videos"))
            .and(query_param("search_term", "test"))
            .respond_with(ResponseTemplate::new(200).set_body_string(fixture(fx)))
            .mount(&server)
            .await;
        let res = client_for(&server).files().search("test").await.expect(fx);
        assert_eq!(res.len(), 1);
        assert_eq!(res[0].file_code, "xxx");
    }
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/search/videos"))
        .respond_with(
            ResponseTemplate::new(200).set_body_string(fixture("search_videos_doc_string_true.json")),
        )
        .mount(&server)
        .await;
    let empty = client_for(&server).files().search("test").await.expect("doc string true");
    assert!(empty.is_empty());
}

#[tokio::test]
async fn error_fixtures_and_envelope_strictness() {
    let server = MockServer::start().await;

    // 29. error_invalid_key_403.json inside HTTP 200
    Mock::given(method("GET"))
        .and(path("/account/info"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("error_invalid_key_403.json")))
        .mount(&server)
        .await;
    let err = client_for(&server).account().get_info().await.unwrap_err();
    assert!(matches!(err, DoodStreamError::Authentication { status: 403, .. }));

    // 30. error_not_found_404.json inside HTTP 200
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/file/info"))
        .respond_with(ResponseTemplate::new(200).set_body_string(fixture("error_not_found_404.json")))
        .mount(&server)
        .await;
    let err = client_for(&server).files().get_info(&["missing"]).await.unwrap_err();
    assert!(matches!(err, DoodStreamError::NotFound { status: 404, .. }));

    // 31. error_rate_limit_429_string_status.json inside HTTP 200
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/account/info"))
        .respond_with(
            ResponseTemplate::new(200)
                .set_body_string(fixture("error_rate_limit_429_string_status.json")),
        )
        .mount(&server)
        .await;
    let err = client_for(&server).account().get_info().await.unwrap_err();
    assert!(matches!(err, DoodStreamError::RateLimit { status: 429, .. }));

    // HTTP 429 + body status 500 MUST remain RateLimit (429), not downgraded!
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/account/info"))
        .respond_with(
            ResponseTemplate::new(429).set_body_string(r#"{"msg":"oops","status":500}"#),
        )
        .mount(&server)
        .await;
    let err = client_for(&server).account().get_info().await.unwrap_err();
    assert!(matches!(err, DoodStreamError::RateLimit { status: 429, .. }));

    // HTTP 500 + body status 429 overrides to RateLimit (429) (allowlist {401,403,404,429})
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/account/info"))
        .respond_with(
            ResponseTemplate::new(500).set_body_string(r#"{"msg":"slow down","status":"429"}"#),
        )
        .mount(&server)
        .await;
    let err = client_for(&server).account().get_info().await.unwrap_err();
    assert!(matches!(err, DoodStreamError::RateLimit { status: 429, .. }));

    // HTTP 3xx treated as non-2xx (not silently accepted even if body says 200)
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/account/info"))
        .respond_with(
            ResponseTemplate::new(302)
                .insert_header("Location", "https://example.com/login")
                .set_body_string(r#"{"msg":"redirect","status":200}"#),
        )
        .mount(&server)
        .await;
    let err = client_for(&server).account().get_info().await.unwrap_err();
    assert!(matches!(err, DoodStreamError::Api { status: 302, .. }));

    // HTTP 200 with missing status + auth phrase -> AuthenticationError
    for msg in ["Invalid key", "INVALID API KEY", "wrong auth token"] {
        server.reset().await;
        Mock::given(method("GET"))
            .and(path("/account/info"))
            .respond_with(
                ResponseTemplate::new(200).set_body_string(format!(r#"{{"msg":"{msg}"}}"#)),
            )
            .mount(&server)
            .await;
        let err = client_for(&server).account().get_info().await.unwrap_err();
        assert!(
            matches!(err, DoodStreamError::Authentication { .. }),
            "expected auth error for msg={msg}, got {err:?}"
        );
    }

    // HTTP 200 with missing status + non-auth msg -> ApiError (never default to 200!)
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/account/info"))
        .respond_with(
            ResponseTemplate::new(200)
                .set_body_string(format!(r#"{{"msg":"bad response {TEST_KEY}"}}"#)),
        )
        .mount(&server)
        .await;
    let err = client_for(&server).account().get_info().await.unwrap_err();
    assert!(matches!(err, DoodStreamError::Api { .. }));
    assert!(!err.to_string().contains(TEST_KEY));

    // HTTP 200 with invalid search_videos string shape -> ApiError with redaction
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/search/videos"))
        .respond_with(
            ResponseTemplate::new(200)
                .set_body_string(format!(r#"{{"msg":"OK","status":200,"result":"boom {TEST_KEY}"}}"#)),
        )
        .mount(&server)
        .await;
    let err = client_for(&server).files().search("q").await.unwrap_err();
    assert!(matches!(err, DoodStreamError::Api { .. }));
    assert!(!format!("{err} {err:?}").contains(TEST_KEY));

    // HTTP 200 with unexpected list shape (object instead of array) -> ApiError
    server.reset().await;
    Mock::given(method("GET"))
        .and(path("/dmca/list"))
        .respond_with(
            ResponseTemplate::new(200)
                .set_body_string(r#"{"msg":"OK","status":200,"result":{"bad":true}}"#),
        )
        .mount(&server)
        .await;
    let err = client_for(&server).account().get_dmca_list(None).await.unwrap_err();
    assert!(matches!(err, DoodStreamError::Api { .. }));
}

#[tokio::test]
async fn created_timestamp_and_file_list_validation() {
    let server = MockServer::start().await;
    let client = client_for(&server);

    // Invalid calendar dates/times rejected
    for bad in [
        "2024-13-01 00:00:00",
        "2024-02-30 10:00:00",
        "2023-02-29 10:00:00",
        "2024-01-01 25:00:00",
        "2024-01-01 10:60:00",
        "2024-01-01",
        "   ",
    ] {
        let err = client
            .files()
            .list(Some(FileListOptions {
                created_timestamp: Some(bad.into()),
                ..Default::default()
            }))
            .await
            .unwrap_err();
        assert!(
            matches!(err, DoodStreamError::Validation { .. }),
            "expected validation error for created={bad}, got {err:?}"
        );
    }

    // Both timestamp and minutes ago rejected
    let err = client
        .files()
        .list(Some(FileListOptions {
            created_timestamp: Some("2024-01-01 00:00:00".into()),
            created_minutes_ago: Some(15),
            ..Default::default()
        }))
        .await
        .unwrap_err();
    assert!(matches!(err, DoodStreamError::Validation { .. }));

    // Negative minutes rejected
    let err = client
        .files()
        .list(Some(FileListOptions {
            created_minutes_ago: Some(-1),
            ..Default::default()
        }))
        .await
        .unwrap_err();
    assert!(matches!(err, DoodStreamError::Validation { .. }));

    // per_page out of 1..=200 rejected
    for bad in [0, 201] {
        let err = client
            .files()
            .list(Some(FileListOptions {
                per_page: Some(bad),
                ..Default::default()
            }))
            .await
            .unwrap_err();
        assert!(matches!(err, DoodStreamError::Validation { .. }));
    }

    // Fixture sanity: also verify account_stats invalid date rejected
    let err = client
        .account()
        .get_stats(Some(AccountStatsOptions {
            from_date: Some("2024-02-30".into()),
            ..Default::default()
        }))
        .await
        .unwrap_err();
    assert!(matches!(err, DoodStreamError::Validation { .. }));
}
