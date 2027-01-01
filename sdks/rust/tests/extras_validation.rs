use doodstream_sdk::{DoodStreamError, EmbedUrlOptions, ExtrasService, SubtitleTrack};

#[test]
fn extract_file_code_handles_all_supported_forms() {
    let extras = ExtrasService::new("https://dood.so/");
    assert_eq!(extras.extract_file_code("abc123").unwrap(), "abc123");
    assert_eq!(extras.extract_file_code("/e/abc123").unwrap(), "abc123");
    assert_eq!(
        extras.extract_file_code("https://dood.re/e/abc123").unwrap(),
        "abc123"
    );
    assert_eq!(
        extras.extract_file_code("http://dood.to/e/abc123?foo=bar").unwrap(),
        "abc123"
    );
    assert_eq!(
        extras.extract_file_code("//dood.la/e/abc123").unwrap(),
        "abc123"
    );
}

#[test]
fn extract_file_code_rejects_invalid_inputs() {
    let extras = ExtrasService::new("https://dood.so");
    for bad in [
        "",
        "   ",
        "/d/abc123",
        "https://dood.re/d/abc123",
        "https://dood.re/e/abc123/extra",
        "/e/abc123/extra",
        "abc 123",
        "abc\t123",
        "https://dood.re/e/abc 123",
        "http://dood.to/e/abc\t123",
        "//dood.la/e/abc 123",
        "/e/abc 123",
        "abc/123",
        "abc?foo=1",
        "abc#frag",
        "https://dood.re/e/",
    ] {
        let err = extras.extract_file_code(bad).unwrap_err();
        assert!(
            matches!(err, DoodStreamError::Validation { .. }),
            "expected Validation error for `{bad}`, got {err:?}"
        );
    }
}

#[test]
fn builds_urls_with_mirror_rewrite_and_path_escaping() {
    let extras = ExtrasService::new("https://custom.embed/");

    let splash = extras
        .build_remote_splash_url("https://dood.re/e/abc%20123", "https://cdn.example/p.jpg")
        .unwrap();
    assert_eq!(
        splash,
        "https://custom.embed/e/abc%2520123?c_poster=https%3A%2F%2Fcdn.example%2Fp.jpg"
    );

    let subs = extras
        .build_remote_subtitles_url(
            "code_1",
            &[
                SubtitleTrack {
                    file_url: "https://cdn.example/en.vtt".into(),
                    label: "English".into(),
                },
                SubtitleTrack {
                    file_url: "https://cdn.example/ar.vtt".into(),
                    label: "Arabic (MSA)".into(),
                },
            ],
        )
        .unwrap();
    assert_eq!(
        subs,
        "https://custom.embed/e/code_1?c1_file=https%3A%2F%2Fcdn.example%2Fen.vtt&c1_label=English&c2_file=https%3A%2F%2Fcdn.example%2Far.vtt&c2_label=Arabic+%28MSA%29"
    );

    let json_url = extras
        .build_remote_subtitle_json_url("/e/code_1", "https://cdn.example/subs.json")
        .unwrap();
    assert_eq!(
        json_url,
        "https://custom.embed/e/code_1?subtitle_json=https%3A%2F%2Fcdn.example%2Fsubs.json"
    );

    let composed = extras
        .build_embed_url(
            "https://dood.la/e/code_1",
            &EmbedUrlOptions {
                poster_url: Some("https://cdn.example/p.jpg".into()),
                subtitles: vec![],
                subtitle_json_url: Some("https://cdn.example/subs.json".into()),
            },
        )
        .unwrap();
    assert_eq!(
        composed,
        "https://custom.embed/e/code_1?c_poster=https%3A%2F%2Fcdn.example%2Fp.jpg&subtitle_json=https%3A%2F%2Fcdn.example%2Fsubs.json"
    );
}

#[test]
fn rejects_simultaneous_subtitles_and_subtitle_json_url() {
    let extras = ExtrasService::new("https://dood.so");
    let err = extras
        .build_embed_url(
            "abc123",
            &EmbedUrlOptions {
                poster_url: None,
                subtitles: vec![SubtitleTrack {
                    file_url: "https://cdn.example/en.vtt".into(),
                    label: "English".into(),
                }],
                subtitle_json_url: Some("https://cdn.example/subs.json".into()),
            },
        )
        .unwrap_err();
    assert!(matches!(err, DoodStreamError::Validation { .. }));
}
