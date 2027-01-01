"""Offline contract tests covering all 21 operations and all 33 canonical fixtures."""

from __future__ import annotations

import io
from datetime import date
from urllib.parse import parse_qs, urlparse

import httpx
import pytest
from pydantic import ValidationError as PydanticValidationError

from conftest import (
    FIXTURES_DIR,
    TEST_API_KEY,
    json_response,
    load_fixture_text,
    load_manifest,
    raw_json_response,
    text_response,
)
from doodstream_sdk import (
    ApiError,
    AuthenticationError,
    DoodStreamClient,
    DoodStreamConfig,
    NotFoundError,
    RateLimitError,
    RetryPolicy,
)


def _make_client(
    handler,
    *,
    base_url: str = "https://doodapi.co/api/",
    max_retries: int = 0,
) -> DoodStreamClient:
    config = DoodStreamConfig(
        api_key=TEST_API_KEY,
        base_url=base_url,
        retry_policy=RetryPolicy(max_retries=max_retries, base_delay=0.0, jitter_factor=0.0),
    )
    return DoodStreamClient(
        config=config,
        transport=httpx.MockTransport(handler),
        sleeper=lambda _: None,
    )


def test_manifest_has_33_fixtures_and_all_are_exercised() -> None:
    manifest = load_manifest()
    fixtures = manifest["fixtures"]
    assert len(fixtures) == 33
    for entry in fixtures:
        assert (FIXTURES_DIR / entry["file"]).is_file()


def test_all_21_operations_and_canonical_fixtures() -> None:
    seen: list[httpx.Request] = []
    consumed_fixtures: set[str] = set()

    def serve(fixture: str, *, status_code: int = 200) -> httpx.Response:
        consumed_fixtures.add(fixture)
        return json_response(fixture, status_code=status_code)

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request)
        path = request.url.path
        if request.method == "POST":
            return serve("upload_local_file.json")
        if path == "/api/account/info":
            return serve("account_info.json")
        if path == "/api/account/stats":
            return serve("account_stats.json")
        if path == "/api/dmca/list":
            return serve("dmca_list.json")
        if path == "/api/upload/server":
            return serve("upload_server.json")
        if path == "/api/file/clone":
            return serve("file_clone.json")
        if path == "/api/upload/url":
            return serve("remote_upload_add.json")
        if path == "/api/urlupload/list":
            return serve("remote_upload_list.json")
        if path == "/api/urlupload/status":
            return serve("remote_upload_status.json")
        if path == "/api/urlupload/slots":
            return serve("remote_upload_slots.json")
        if path == "/api/urlupload/actions":
            return serve("remote_upload_actions.json")
        if path == "/api/folder/create":
            return serve("folder_create.json")
        if path == "/api/folder/rename":
            return serve("folder_rename.json")
        if path == "/api/folder/list":
            return serve("folder_list.json")
        if path == "/api/file/list":
            return serve("file_list.json")
        if path == "/api/file/check":
            return serve("file_check.json")
        if path == "/api/file/info":
            return serve("file_info.json")
        if path == "/api/file/image":
            return serve("file_image.json")
        if path == "/api/file/rename":
            return serve("file_rename.json")
        if path == "/api/file/move":
            return serve("file_move.json")
        if path == "/api/search/videos":
            return serve("search_videos.json")
        raise AssertionError(f"Unexpected request: {request.method} {request.url}")

    with _make_client(handler) as client:
        # 1. account/info
        info = client.account.get_info()
        assert info.email == "email@test.com"
        assert info.balance == "0.00000"
        assert info.storage_used == 24186265
        assert info.storage_left == 128824832615
        assert info.is_storage_unlimited is False
        assert info.premium_expire == "2025-10-24 21:00:00"
        with pytest.raises((PydanticValidationError, TypeError)):
            info.email = "other@test.com"  # type: ignore[misc]

        # 2. account/stats
        stats = client.account.get_stats(
            last=7,
            from_date=date(2017, 8, 11),
            to_date="2017-08-12",
        )
        assert len(stats) == 2
        assert stats[0].profit_views == "0.00000"
        assert stats[0].downloads == 0
        assert stats[0].views == 0
        assert stats[0].day == "2017-08-11"
        assert stats[0].profit_total == "0.00000"
        q = parse_qs(urlparse(str(seen[-1].url)).query)
        assert q["from_date"] == ["2017-08-11"]
        assert q["to_date"] == ["2017-08-12"]
        assert q["last"] == ["7"]

        # 3. dmca/list
        dmca = client.account.get_dmca_list(per_page=100, page=2)
        assert len(dmca) == 1
        assert dmca[0].file_code == "xxx"
        assert dmca[0].folder_id == "0"
        assert dmca[0].protected_download == "yyy"
        assert dmca[0].protected_embed == "zzz"
        assert dmca[0].reported_on == "2017-08-11 04:30:07"
        assert dmca[0].disabled_on == "2017-08-11 05:00:07"

        # 4. upload/server
        server = client.upload.get_upload_server()
        assert server.url == "https://xxx.cloudatacdn.com/upload/01"

        # 5. POST {uploadServerUrl} (via high-level upload_file)
        uploaded = client.upload.upload_file(
            file_obj=io.BytesIO(b"video-bytes"),
            filename="clip.mp4",
            folder_id="42",
        )
        assert len(uploaded) == 1
        assert uploaded[0].file_code == "xxx"
        assert uploaded[0].can_play is True
        assert uploaded[0].size == 123456
        assert uploaded[0].length == 123456
        assert uploaded[0].protected_download == "https://dood.to/d/zzz"
        upload_req = seen[-1]
        assert upload_req.method == "POST"
        assert str(upload_req.url) == f"https://xxx.cloudatacdn.com/upload/01?{TEST_API_KEY}"
        body = upload_req.read()
        assert b'name="api_key"' in body
        assert TEST_API_KEY.encode() in body
        assert b'name="fld_id"' in body
        assert b"42" in body
        assert b'filename="clip.mp4"' in body
        assert b"video-bytes" in body

        # 6. file/clone
        cloned = client.upload.clone_file("abc123", folder_id="9")
        assert cloned.file_code == "xxx"
        assert cloned.protected_download == "https://dood.la/d/yyy"

        # 7. upload/url
        added = client.remote_upload.add(
            "https://example.com/a b.mp4",
            folder_id="0",
            new_title="My Video",
        )
        assert added.file_code == "98zukoh5jqiw"
        assert added.new_title == ""
        assert added.total_slots == 100
        assert added.used_slots == 0
        q_add = parse_qs(urlparse(str(seen[-1].url)).query)
        assert q_add["url"] == ["https://example.com/a b.mp4"]
        assert q_add["new_title"] == ["My Video"]

        # 8. urlupload/list
        ru_list = client.remote_upload.list()
        assert len(ru_list) == 1
        assert ru_list[0].file_code == "98zukoh5jqiw"
        assert ru_list[0].folder_id == "0"
        assert ru_list[0].bytes_total == 0
        assert ru_list[0].bytes_downloaded == 0

        # 9. urlupload/status
        ru_status = client.remote_upload.get_status("hjsnr087johj")
        assert len(ru_status) == 1
        assert ru_status[0].file_code == "hjsnr087johj"

        # 10. urlupload/slots
        slots = client.remote_upload.get_slots()
        assert slots.total_slots == 100
        assert slots.used_slots == 10

        # 11. urlupload/actions (+ convenience methods)
        action = client.remote_upload.restart_errors()
        assert action.msg == "Errors restarted"
        assert action.status == 200
        assert action.server_time == "2017-08-11 04:30:07"
        assert parse_qs(urlparse(str(seen[-1].url)).query)["restart_errors"] == ["1"]

        client.remote_upload.clear_errors()
        assert parse_qs(urlparse(str(seen[-1].url)).query)["clear_errors"] == ["1"]

        client.remote_upload.clear_all()
        assert parse_qs(urlparse(str(seen[-1].url)).query)["clear_all"] == ["1"]

        client.remote_upload.delete_transfer("abc123")
        assert parse_qs(urlparse(str(seen[-1].url)).query)["delete_code"] == ["abc123"]

        # 12. folder/create
        created = client.folders.create("New Folder", parent_id="10")
        assert created.folder_id == "1234567"

        # 13. folder/rename
        assert client.folders.rename("123", "Renamed") is True

        # 14. folder/list
        contents = client.folders.list(folder_id="0", only_folders=False)
        assert len(contents.folders) == 1
        assert contents.folders[0].folder_id == "123"
        assert len(contents.files) == 1
        assert contents.files[0].is_public is True
        assert contents.files[0].can_play is True
        assert parse_qs(urlparse(str(seen[-1].url)).query)["only_folders"] == ["0"]

        # 15. file/list (with created int minutes ago and string timestamp)
        page = client.files.list(page=1, per_page=25, folder_id="0", created=60)
        assert page.total_pages == 1
        assert page.results_total == 1
        assert page.results == 1
        assert page.files[0].is_public is True
        assert parse_qs(urlparse(str(seen[-1].url)).query)["created"] == ["60"]

        client.files.list(created="2027-01-01 00:00:00")
        assert parse_qs(urlparse(str(seen[-1].url)).query)["created"] == ["2027-01-01 00:00:00"]

        # 16. file/check (list joined with comma)
        statuses = client.files.check_status(["xxx", "yyy"])
        assert len(statuses) == 1
        assert statuses[0].status == "Active"
        assert statuses[0].file_code == "xxx"
        assert parse_qs(urlparse(str(seen[-1].url)).query)["file_code"] == ["xxx,yyy"]

        # 17. file/info
        infos = client.files.get_info("xxx")
        assert len(infos) == 1
        assert infos[0].last_view is None
        assert infos[0].protected_download == "/d/zzz"
        assert infos[0].size == 123456
        assert infos[0].can_play is True

        # 18. file/image
        images = client.files.get_images("xxx")
        assert len(images) == 1
        assert images[0].thumb_img == "https://img.doodcdn.io/thumbnails/xxx.jpg"

        # 19. file/rename
        assert client.files.rename("xxx", "New Title") is True

        # 20. file/move
        assert client.files.move("xxx", "0") is True

        # 21. search/videos
        results = client.files.search("test file")
        assert len(results) == 1
        assert results[0].file_code == "xxx"
        assert results[0].is_public is True
        assert parse_qs(urlparse(str(seen[-1].url)).query)["search_term"] == ["test file"]

    # Every happy fixture should have been exercised (21 happy fixtures)
    happy_files = {
        f["file"] for f in load_manifest()["fixtures"] if f["kind"] == "happy"
    }
    assert happy_files == consumed_fixtures


def test_all_quirk_and_error_fixtures() -> None:
    responses: dict[str, httpx.Response] = {
        "/api/account/info": json_response("account_info_premium_typo_and_string_storage.json"),
        "/api/account/stats": json_response("account_stats_empty_object.json"),
        "/api/folder/rename": json_response("folder_rename_string_true.json"),
        "/api/folder/list": json_response("folder_list_only_folders_missing_files.json"),
        "/api/file/list": json_response("file_list_public_field.json"),
        "/api/search/videos": json_response("search_videos_live_array.json"),
    }

    with _make_client(lambda req: responses[req.url.path]) as client:
        info = client.account.get_info()
        assert info.storage_left == 128824832615
        assert info.is_storage_unlimited is False
        assert info.premium_expire == "2025-10-24 21:00:00"

        assert client.account.get_stats() == []
        assert client.folders.rename("1", "a") is True

        contents = client.folders.list(only_folders=True)
        assert len(contents.folders) == 1
        assert contents.files == []

        page = client.files.list()
        assert page.files[0].is_public is True
        assert page.files[1].is_public is False
        assert page.files[1].can_play is False

        assert len(client.files.search("test")) == 1

    # Unlimited storage & doc string "true" search response
    responses2 = {
        "/api/account/info": json_response("account_info_unlimited_storage.json"),
        "/api/search/videos": json_response("search_videos_doc_string_true.json"),
        "/api/upload/server": json_response("upload_server.json"),
        "/upload/01": text_response(
            load_fixture_text("upload_cdn_html_error.txt"), status_code=502
        ),
    }
    with _make_client(lambda req: responses2[req.url.path]) as client:
        info_unl = client.account.get_info()
        assert info_unl.storage_left is None
        assert info_unl.is_storage_unlimited is True
        assert client.files.search("nothing") == []

        with pytest.raises(ApiError) as exc_info:
            client.upload.upload_file(file_obj=io.BytesIO(b"abc"), filename="a.mp4")
        assert exc_info.value.status == 502
        assert "502 Bad Gateway" in (exc_info.value.body_snippet or "")

    # Error fixtures inside HTTP 200
    with _make_client(lambda _: json_response("error_invalid_key_403.json")) as client:
        with pytest.raises(AuthenticationError) as exc_info:
            client.account.get_info()
        assert exc_info.value.status == 403

    with _make_client(lambda _: json_response("error_not_found_404.json")) as client:
        with pytest.raises(NotFoundError) as exc_info:
            client.files.get_info("missing")
        assert exc_info.value.status == 404

    with _make_client(lambda _: json_response("error_rate_limit_429_string_status.json")) as client:
        with pytest.raises(RateLimitError) as exc_info:
            client.account.get_info()
        assert exc_info.value.status == 429


def test_account_info_premium_expire_fallback_and_folder_list_null_lists() -> None:
    with _make_client(
        lambda _: raw_json_response(
            {
                "msg": "OK",
                "status": 200,
                "result": {
                    "email": "a@b.com",
                    "balance": "1.23000",
                    "storage_used": 10,
                    "storage_left": None,
                    "premium_expire": "2028-01-01 00:00:00",
                },
            }
        )
    ) as client:
        info = client.account.get_info()
        assert info.premium_expire == "2028-01-01 00:00:00"
        assert info.storage_left is None
        assert info.is_storage_unlimited is False

    with _make_client(
        lambda _: raw_json_response(
            {
                "msg": "OK",
                "status": 200,
                "result": {
                    "email": "a@b.com",
                    "balance": "1.23000",
                    "storage_used": 10,
                    "storage_left": None,
                    "premim_expire": "",
                    "premium_expire": "2029-06-01 00:00:00",
                },
            }
        )
    ) as client:
        info = client.account.get_info()
        assert info.premium_expire == "2029-06-01 00:00:00"

    with _make_client(
        lambda _: raw_json_response(
            {
                "msg": "OK",
                "status": 200,
                "result": {"folders": None, "files": None},
            }
        )
    ) as client:
        contents = client.folders.list()
        assert contents.folders == []
        assert contents.files == []


@pytest.mark.parametrize("result_value", [None, "", "true", " FALSE ", "True", {}])
def test_search_videos_tolerates_documented_empty_quirks(result_value) -> None:
    with _make_client(
        lambda _: raw_json_response({"msg": "OK", "status": 200, "result": result_value})
    ) as client:
        assert client.files.search("q") == []


@pytest.mark.parametrize("result_value", ["unexpected", "error", {"foo": "bar"}, 123])
def test_search_videos_rejects_unexpected_non_empty_values(result_value) -> None:
    with _make_client(
        lambda _: raw_json_response({"msg": "OK", "status": 200, "result": result_value})
    ) as client:
        with pytest.raises(ApiError):
            client.files.search("q")


def test_missing_envelope_status_never_defaults_to_200() -> None:
    with _make_client(lambda _: raw_json_response({"msg": "OK", "result": {}})) as client:
        with pytest.raises(ApiError):
            client.account.get_info()

    with _make_client(
        lambda _: raw_json_response({"msg": "Invalid API key please check"})
    ) as client:
        with pytest.raises(AuthenticationError):
            client.account.get_info()

    with _make_client(lambda _: raw_json_response({"msg": "Wrong auth"})) as client:
        with pytest.raises(AuthenticationError):
            client.account.get_info()

    with _make_client(
        lambda _: raw_json_response({"msg": "Invalid key", "status": None})
    ) as client:
        with pytest.raises(AuthenticationError):
            client.account.get_info()


def test_all_33_fixtures_are_covered_by_contract_tests() -> None:
    # Sanity check that every manifest entry file exists and is non-empty.
    manifest = load_manifest()
    assert len({entry["file"] for entry in manifest["fixtures"]}) == 33
    for entry in manifest["fixtures"]:
        text = load_fixture_text(entry["file"])
        assert len(text.strip()) > 0
