# Milestone 1: OpenAPI 3.1 Spec, Contract Fixtures & Scalar Docs Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Establish the canonical DoodStream OpenAPI 3.1.0 specification, 33 shared synthetic contract fixtures, starter cURL code snippets, static Scalar UI documentation, long-tail codegen configs, CI/Pages workflows, and multi-language root README hub.

**Architecture:** Single-source-of-truth contract under `spec/` (`openapi.yaml`, `fixtures/`, `snippets/`, `codegen/`) paired with a zero-duplication static Scalar UI (`docs/api/index.html`) whose GitHub Pages workflow bundles `spec/openapi.yaml` and `spec/snippets/` into `_site/`. All structural, `$ref`, wire-quirk, security, and staging guarantees are verified offline via a zero-dependency `python3 -m unittest` + `ruby -ryaml` test suite under `spec/tests/`.

**Tech Stack:** OpenAPI 3.1.0 (YAML), `@scalar/api-reference@1.89.0` (jsDelivr ESM), OpenAPI Generator & Microsoft Kiota configs, GitHub Actions & GitHub Pages, Python 3.12 stdlib `unittest` + Ruby stdlib `yaml`/`json` (zero pip/npm installs required locally).

**Spec:** `docs/superpowers/specs/2027-01-01-doodstream-sdk-design.md`

## Global Constraints

- Default API base URL: `https://doodapi.co/api` (trailing slash normalized away); default embed base URL: `https://dood.so`; rate limit: 10 req/s (`{"msg":"Too Many Requests","status":"429"}`).
- Exact 21 HTTP operations across 5 tags: Account (3), Upload (3), Remote Upload (5), Folders (3), Files (7) — operation #5 (`uploadLocalFile`) targets dynamic CDN host `{uploadServerUrl}?{api_key}` via `multipart/form-data` (`api_key`, `file`, optional `fld_id`), and there are 3 zero-network Embed Extras URL builders plus `buildEmbedUrl` (documented in `info.description`, not as HTTP paths).
- Verified January 2027 package coordinates & targets for all 12 first-class SDKs (initial version `1.0.0`):
  - C# / .NET (`net10.0` LTS / `net11.0` STS): `DoodStream.Sdk`
  - TypeScript / Node (`Node >=24` → Node 26 Active LTS `26.15.1`, TS `7.1.2`, RN `0.89.1` / Expo SDK `58`): `@msolimanacc/doodstream-sdk`
  - Python (`>=3.12` → 3.14 / 3.15, `httpx 0.29.0`, `pydantic 2.14.4`): `doodstream-sdk`
  - Go (`go 1.26` → `1.27.5`, starts at `v1.0.0`, no `/v2` suffix): `github.com/msolimanacc/DoodStream/sdks/go`
  - Java (21 & 25 LTS, Jackson 3 LTS `3.1.10`, JUnit 6 `6.1.3`): `io.github.msolimanacc:doodstream-sdk`
  - PHP (`>=8.4` → 8.5 / 8.6, PSR-18 / Guzzle `8.9.1`, PHPUnit `13.5.7`): `msolimanacc/doodstream-sdk`
  - Rust (2024 edition, MSRV `1.85.0` → `1.101.0`, `reqwest 0.13.6`, `tokio 1.53.5` LTS): `doodstream-sdk`
  - Ruby (`>=3.4` → 4.0 / 4.1, `faraday 2.17.0`, `rspec 3.13.2`): `doodstream-sdk`
  - Elixir (`~> 1.18` + OTP `27` → `1.20.5` + OTP `28/29`, `req 0.7.5`): `doodstream_sdk`
  - Kotlin (Full KMP: `android` via `com.android.kotlin.multiplatform.library` `minSdk 24`/`compileSdk 37`, `jvm`, `iosArm64`, `iosSimulatorArm64`, `macosArm64`; Kotlin `2.5.0`, Ktor `3.6.3`): `io.github.msolimanacc:doodstream-sdk-kotlin`
  - Swift (`6.4.4`, `swift-tools-version: 6.0`, `.iOS(.v15)`/`.macOS(.v12)`/`.tvOS(.v15)`/`.watchOS(.v9)`/`.visionOS(.v1)`, Swift Testing): `DoodStreamSDK`
  - Dart / Flutter (Pure Dart `sdk: ^3.8.0` → Dart `3.14.5` / Flutter `3.50.4`, `http ^1.7.0`): `doodstream_sdk`
- Scalar UI pinned strictly to `https://cdn.jsdelivr.net/npm/@scalar/api-reference@1.89.0/esm.js` with `url: './openapi.yaml'`, `theme: 'default'`, `layout: 'modern'`, `showDeveloperTools: 'never'`, `agent: { disabled: true }`, `telemetry: false`, `hideTestRequestButton: true`, and NO active third-party `proxyUrl`.
- Synthetic fixtures only, derived from `https://doodstream.com/api-docs`; zero live API credentials committed anywhere.
- Legacy root C# files (`DoodStream/`, `DoodStream.Console/`, `DoodStream.sln`) remain untouched during Milestone 1 (removed in Milestone 2 when `sdks/csharp/` ships).
- Local verification uses zero external pip/npm installs (`python3 -m unittest` + `ruby -ryaml -rjson`); CI additionally runs `@redocly/cli` OpenAPI 3.1 lint.

## Review Focus

1. **Broken relative `$ref` paths after GitHub Pages staging:** `docs/api/index.html` fetches `./openapi.yaml`, which `$ref`s `./snippets/<lang>/<operationId>.<ext>`. If `docs-pages.yml` copies `spec/snippets/` into `_site/spec/snippets/` instead of `_site/snippets/`, Scalar fails to load code samples in production. *(Pinned by temporary-directory staging `$ref` test in Task 4 and workflow staging assertions in Task 5.)*
2. **Dangling internal/external `$ref`s or duplicate `operationId`s:** OpenAPI Generator, Kiota, and Scalar reject unresolved `#/components/...` pointers, missing external snippet files, or duplicate `operationId`s. *(Pinned by full `$ref` graph and `operationId` uniqueness tests in Task 2.)*
3. **YAML implicit scalar coercion on DoodStream's stringly-typed quirks:** Unquoted `true`, `429`, `0`, or `2017-08-11` in YAML examples silently becomes boolean/int/date instead of string, distorting wire fidelity. *(Pinned by strict Python `type(...) is str` assertions in Tasks 1 and 2.)*
4. **Dynamic upload host mis-modeling (`uploadLocalFile`):** Modeling operation #5 under `https://doodapi.co/api` misleads codegen and developers because `POST {uploadServerUrl}?{api_key}` hits a dynamic CDN node returned by `GET /upload/server`. *(Pinned by operation-level `servers` override + `multipart/form-data` schema assertions in Task 2.)*
5. **Accidental API-key or third-party proxy exposure in static docs/fixtures:** Enabling `proxyUrl: 'https://proxy.scalar.com'`, omitting `hideTestRequestButton: true`, or committing live-looking keys in fixtures leaks credentials. *(Pinned by secret-hygiene regex checks in Task 1 and Scalar config security assertions in Task 4.)*

---

## File Structure

- `spec/tests/_helpers.py` — Shared `REPO_ROOT`, `load_json(path)`, `load_yaml(path)` (via `ruby -ryaml -rjson`), `resolve_json_pointer(doc, pointer)`, and `collect_refs(node)`.
- `spec/fixtures/manifest.json` — Registry of all 33 canonical fixtures (`file`, `operationId`, `kind`, `format`, `quirks`).
- `spec/fixtures/*.json` (32 files) + `spec/fixtures/upload_cdn_html_error.txt` (1 file) — Synthetic happy-path, error, and upstream-quirk responses derived from `https://doodstream.com/api-docs`.
- `spec/tests/test_fixtures.py` — Offline contract checks for all 33 fixtures, wire-key spellings, scalar types, and credential hygiene.
- `spec/openapi.yaml` — Canonical OpenAPI 3.1.0 specification covering all 21 HTTP operations, `apiKeyQuery`, `info.x-scalar-sdk-installation` (all 12 SDKs), polymorphic quirk schemas, dynamic CDN server override for `uploadLocalFile`, and `$ref`-backed cURL `x-codeSamples`.
- `spec/snippets/curl/<operationId>.sh` (21 files) + `spec/snippets/README.md` — Verified starter cURL examples referenced via `$ref` from `spec/openapi.yaml`.
- `spec/tests/test_openapi.py` — Structural, `$ref`, `operationId`, quirk-type, server-override, and SDK-installation assertions for `spec/openapi.yaml`.
- `spec/codegen/openapitools.json`, `spec/codegen/kiota-config.json`, `spec/codegen/generate.sh`, `spec/codegen/README.md` — Long-tail codegen configs and caveats doc.
- `spec/tests/test_codegen.py` — JSON validity, spec-path reference, shell syntax, and caveats assertions for `spec/codegen/`.
- `docs/api/index.html` + `docs/api/README.md` — Static Scalar UI (`@scalar/api-reference@1.89.0`) and self-hosted Scalar Go proxy documentation.
- `spec/tests/test_scalar_docs.py` — Scalar version/config/security assertions plus real temp-dir `_site/` staging `$ref` resolution test.
- `.github/workflows/ci-spec.yml` + `.github/workflows/docs-pages.yml` — Spec validation CI workflow and GitHub Pages bundle/deploy workflow.
- `spec/tests/test_workflows.py` — Trigger, minimal permission, lint step, `_site/` staging path, and pre-deploy smoke-check assertions.
- `README.md` + `spec/tests/test_readme.py` — Multi-language SDK monorepo hub README and link/coordinate verification test.

---

### Task 1: Shared YAML Loader Helper, Contract Fixtures & Manifest

**Files:**
- Create: `spec/tests/_helpers.py`
- Create: `spec/fixtures/manifest.json`
- Create: `spec/fixtures/*.json` (32 files) and `spec/fixtures/upload_cdn_html_error.txt` (1 file)
- Test: `spec/tests/test_fixtures.py`

**Interfaces:**
- Consumes: Official wire schemas & quirk rules from Spec §4.1, §4.3, and §7.2.
- Produces (`spec/tests/_helpers.py`):
  - `REPO_ROOT: Path`
  - `load_json(path: Path) -> Any`
  - `load_yaml(path: Path) -> Any` (runs `ruby -ryaml -rjson -e 'puts JSON.generate(YAML.safe_load(File.read(ARGV[0]), aliases: true))' <path>` and decodes with `json.loads`; raises `RuntimeError` on non-zero exit)
  - `resolve_json_pointer(doc: Any, pointer: str) -> Any` (resolves `#/a/b` with RFC 6901 `~1`/`~0` unescaping; raises `KeyError`/`IndexError` if missing)
  - `collect_refs(node: Any) -> list[str]` (recursively collects all string values under key `"$ref"`)
  - Import rule for all test files: prepend `str(Path(__file__).resolve().parent)` to `sys.path` if absent so both `python3 -m unittest spec/tests/test_foo.py -v` and `python3 -m unittest discover -s spec/tests -v` work identically.
- Produces (`spec/fixtures/manifest.json`):
  - Object `{"version": "1.0.0", "source": "https://doodstream.com/api-docs", "fixtures": [...]}`
  - Each entry: `{"file": str, "operationId": str | None, "kind": "happy" | "quirk" | "error", "format": "json" | "text", "quirks": list[str]}`
- Exact 33 fixture files:
  - Happy (21): `account_info.json`, `account_stats.json`, `dmca_list.json`, `upload_server.json`, `upload_local_file.json`, `file_clone.json`, `remote_upload_add.json`, `remote_upload_list.json`, `remote_upload_status.json`, `remote_upload_slots.json`, `remote_upload_actions.json`, `folder_create.json`, `folder_rename.json`, `folder_list.json`, `file_list.json`, `file_check.json`, `file_info.json`, `file_image.json`, `file_rename.json`, `file_move.json`, `search_videos.json`.
  - Quirk / Error (12): `error_rate_limit_429_string_status.json`, `error_invalid_key_403.json`, `error_not_found_404.json`, `account_stats_empty_object.json`, `account_info_premium_typo_and_string_storage.json`, `account_info_unlimited_storage.json`, `folder_rename_string_true.json`, `folder_list_only_folders_missing_files.json`, `file_list_public_field.json`, `search_videos_live_array.json`, `search_videos_doc_string_true.json`, `upload_cdn_html_error.txt`.

- [ ] **Step 1: Write the failing test `spec/tests/test_fixtures.py`**

```python
import re
import sys
import unittest
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

from _helpers import REPO_ROOT, load_json  # noqa: E402

FIXTURES_DIR = REPO_ROOT / "spec" / "fixtures"
EXPECTED_HAPPY = {
    "account_info.json", "account_stats.json", "dmca_list.json",
    "upload_server.json", "upload_local_file.json", "file_clone.json",
    "remote_upload_add.json", "remote_upload_list.json",
    "remote_upload_status.json", "remote_upload_slots.json",
    "remote_upload_actions.json", "folder_create.json", "folder_rename.json",
    "folder_list.json", "file_list.json", "file_check.json", "file_info.json",
    "file_image.json", "file_rename.json", "file_move.json", "search_videos.json",
}
EXPECTED_QUIRK_ERROR = {
    "error_rate_limit_429_string_status.json", "error_invalid_key_403.json",
    "error_not_found_404.json", "account_stats_empty_object.json",
    "account_info_premium_typo_and_string_storage.json",
    "account_info_unlimited_storage.json", "folder_rename_string_true.json",
    "folder_list_only_folders_missing_files.json", "file_list_public_field.json",
    "search_videos_live_array.json", "search_videos_doc_string_true.json",
    "upload_cdn_html_error.txt",
}


class FixturesTest(unittest.TestCase):
    def test_manifest_lists_exact_33_fixtures_and_all_exist(self):
        manifest = load_json(FIXTURES_DIR / "manifest.json")
        self.assertEqual(manifest["source"], "https://doodstream.com/api-docs")
        entries = manifest["fixtures"]
        self.assertEqual(len(entries), 33)
        names = {e["file"] for e in entries}
        self.assertEqual(names, EXPECTED_HAPPY | EXPECTED_QUIRK_ERROR)
        for e in entries:
            self.assertIn(e["kind"], {"happy", "quirk", "error"})
            self.assertIn(e["format"], {"json", "text"})
            path = FIXTURES_DIR / e["file"]
            self.assertTrue(path.is_file(), f"Missing fixture: {path}")
            if e["format"] == "json":
                load_json(path)

    def test_quirk_wire_fidelity_and_types(self):
        rl = load_json(FIXTURES_DIR / "error_rate_limit_429_string_status.json")
        self.assertIs(type(rl["status"]), str)
        self.assertEqual(rl["status"], "429")

        stats = load_json(FIXTURES_DIR / "account_stats_empty_object.json")
        self.assertEqual(stats["result"], {})
        self.assertIn("Not enough reports data", stats["msg"])

        typo = load_json(FIXTURES_DIR / "account_info_premium_typo_and_string_storage.json")
        self.assertIn("premim_expire", typo["result"])
        self.assertIs(type(typo["result"]["storage_left"]), str)

        unlim = load_json(FIXTURES_DIR / "account_info_unlimited_storage.json")
        self.assertEqual(unlim["result"]["storage_left"], "unlimited")

        ren = load_json(FIXTURES_DIR / "folder_rename_string_true.json")
        self.assertIs(type(ren["result"]), str)
        self.assertEqual(ren["result"], "true")

        fl_only = load_json(FIXTURES_DIR / "folder_list_only_folders_missing_files.json")
        self.assertIn("folders", fl_only["result"])
        self.assertTrue("files" not in fl_only["result"] or fl_only["result"]["files"] is None)

        fl_pub = load_json(FIXTURES_DIR / "file_list_public_field.json")
        self.assertEqual(fl_pub["result"]["files"][0]["public"], "1")

        sv_arr = load_json(FIXTURES_DIR / "search_videos_live_array.json")
        self.assertIsInstance(sv_arr["result"], list)
        self.assertIn("public", sv_arr["result"][0])

        sv_str = load_json(FIXTURES_DIR / "search_videos_doc_string_true.json")
        self.assertIs(type(sv_str["result"]), str)
        self.assertEqual(sv_str["result"], "true")

        html_err = (FIXTURES_DIR / "upload_cdn_html_error.txt").read_text(encoding="utf-8")
        self.assertIn("<html", html_err.lower())

    def test_inconsistent_wire_key_spellings_preserved(self):
        self.assertIn("file_code", load_json(FIXTURES_DIR / "dmca_list.json")["result"][0])
        self.assertIn("protected_download", load_json(FIXTURES_DIR / "file_clone.json")["result"])
        self.assertIn("filecode", load_json(FIXTURES_DIR / "upload_local_file.json")["result"][0])
        self.assertIn("protected_dl", load_json(FIXTURES_DIR / "file_info.json")["result"][0])
        self.assertIn("folder_id", load_json(FIXTURES_DIR / "remote_upload_list.json")["result"][0])
        self.assertIn("total_slots", load_json(FIXTURES_DIR / "remote_upload_add.json"))
        self.assertIn("total_slots", load_json(FIXTURES_DIR / "remote_upload_slots.json"))

    def test_no_live_api_key_patterns(self):
        for p in sorted(FIXTURES_DIR.iterdir()):
            if p.name == "manifest.json":
                continue
            text = p.read_text(encoding="utf-8")
            self.assertIsNone(
                re.search(r"key=(?!YOUR_API_KEY|test_key|\{)[A-Za-z0-9]{16,}", text),
                f"Suspicious key-like value in {p.name}",
            )
```

- [ ] **Step 2: Run test to verify it fails**

Run: `python3 -m unittest spec/tests/test_fixtures.py -v`
Expected: FAIL with `ModuleNotFoundError: No module named '_helpers'`

- [ ] **Step 3: Implement `spec/tests/_helpers.py`, `spec/fixtures/manifest.json`, and all 33 fixture files**

Write `spec/tests/_helpers.py` exposing the exact helper signatures above, create `spec/fixtures/manifest.json` registering all 33 fixtures mapped to their `operationId` (`None` for shared error fixtures), and populate every fixture directly from the `https://doodstream.com/api-docs` response shapes and Spec §4.1/§4.3/§7.2 quirks (using synthetic placeholder values like `email@test.com`, `xxx`, `98zukoh5jqiw`, `2017-08-11 04:30:07`, `"0.00000"`, and `https://dood.to/...` / `https://img.doodcdn.io/...`). Keep `search_videos.json` aligned with the live array shape (`result: FileListItem[]`), `search_videos_live_array.json` covering the array quirk fixture, and `search_videos_doc_string_true.json` covering `"result": "true"`. Keep `upload_cdn_html_error.txt` as a realistic 502 Bad Gateway HTML snippet.

- [ ] **Step 4: Run test to verify it passes**

Run: `python3 -m unittest spec/tests/test_fixtures.py -v`
Expected: PASS (4 tests OK)

- [ ] **Step 5: Commit**

```bash
git add spec/tests/_helpers.py spec/tests/test_fixtures.py spec/fixtures/
git commit -m "feat(spec): add shared YAML helper and 33 DoodStream contract fixtures"
```

---

### Task 2: Canonical OpenAPI 3.1.0 Spec & Starter cURL Snippets

**Files:**
- Create: `spec/openapi.yaml`
- Create: `spec/snippets/curl/<operationId>.sh` (21 files)
- Create: `spec/snippets/README.md`
- Test: `spec/tests/test_openapi.py`

**Interfaces:**
- Consumes: `spec/tests/_helpers.py` (`load_yaml`, `resolve_json_pointer`, `collect_refs`, `REPO_ROOT`); Spec §4.1–§4.3, §6.1–§6.2, §7.1.
- Produces:
  - `spec/openapi.yaml` (`openapi: "3.1.0"`, server `https://doodapi.co/api`, `components.securitySchemes.apiKeyQuery`, `info.x-scalar-sdk-installation` for all 12 SDKs, and exact 21 operations below):
    - Tag `Account`: `getAccountInfo` (`GET /account/info`), `getAccountStats` (`GET /account/stats`), `getDmcaList` (`GET /dmca/list`)
    - Tag `Upload`: `getUploadServer` (`GET /upload/server`), `uploadLocalFile` (`POST /upload/{node}` with operation-level `servers: [{ url: "{uploadServerOrigin}", variables: { uploadServerOrigin: { default: "https://xxx.cloudatacdn.com" } } }]`, required `node` path param default `"01"`, query param `key` omitted in favor of documented `?{api_key}`, and `multipart/form-data` body `api_key`, `file` binary, optional `fld_id`), `cloneFile` (`GET /file/clone`)
    - Tag `Remote Upload`: `addRemoteUpload` (`GET /upload/url`), `listRemoteUploads` (`GET /urlupload/list`), `getRemoteUploadStatus` (`GET /urlupload/status`), `getRemoteUploadSlots` (`GET /urlupload/slots`), `performRemoteUploadActions` (`GET /urlupload/actions`)
    - Tag `Folders`: `createFolder` (`GET /folder/create`), `renameFolder` (`GET /folder/rename`), `listFolders` (`GET /folder/list`)
    - Tag `Files`: `listFiles` (`GET /file/list`), `checkFileStatus` (`GET /file/check`), `getFileInfo` (`GET /file/info`), `getFileImages` (`GET /file/image`), `renameFile` (`GET /file/rename`), `moveFile` (`GET /file/move`), `searchVideos` (`GET /search/videos`)
  - Every operation defines `x-codeSamples: [{ lang: shell, label: cURL, source: { $ref: "./snippets/curl/<operationId>.sh" } }]`.
  - Every snippet file in `spec/snippets/curl/<operationId>.sh` uses `DOODSTREAM_API_KEY` env var placeholder (never a hardcoded key) and hits the matching path (`https://doodapi.co/api/...`, or `$UPLOAD_SERVER_URL?$DOODSTREAM_API_KEY` for `uploadLocalFile`).

- [ ] **Step 1: Write the failing test `spec/tests/test_openapi.py`**

```python
import sys
import unittest
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

from _helpers import REPO_ROOT, collect_refs, load_yaml, resolve_json_pointer  # noqa: E402

EXPECTED_OPS = {
    "getAccountInfo": ("/account/info", "get", "Account"),
    "getAccountStats": ("/account/stats", "get", "Account"),
    "getDmcaList": ("/dmca/list", "get", "Account"),
    "getUploadServer": ("/upload/server", "get", "Upload"),
    "uploadLocalFile": ("/upload/{node}", "post", "Upload"),
    "cloneFile": ("/file/clone", "get", "Upload"),
    "addRemoteUpload": ("/upload/url", "get", "Remote Upload"),
    "listRemoteUploads": ("/urlupload/list", "get", "Remote Upload"),
    "getRemoteUploadStatus": ("/urlupload/status", "get", "Remote Upload"),
    "getRemoteUploadSlots": ("/urlupload/slots", "get", "Remote Upload"),
    "performRemoteUploadActions": ("/urlupload/actions", "get", "Remote Upload"),
    "createFolder": ("/folder/create", "get", "Folders"),
    "renameFolder": ("/folder/rename", "get", "Folders"),
    "listFolders": ("/folder/list", "get", "Folders"),
    "listFiles": ("/file/list", "get", "Files"),
    "checkFileStatus": ("/file/check", "get", "Files"),
    "getFileInfo": ("/file/info", "get", "Files"),
    "getFileImages": ("/file/image", "get", "Files"),
    "renameFile": ("/file/rename", "get", "Files"),
    "moveFile": ("/file/move", "get", "Files"),
    "searchVideos": ("/search/videos", "get", "Files"),
}

EXPECTED_COORDINATES = [
    "DoodStream.Sdk",
    "@msolimanacc/doodstream-sdk",
    "doodstream-sdk",
    "github.com/msolimanacc/DoodStream/sdks/go",
    "io.github.msolimanacc:doodstream-sdk",
    "msolimanacc/doodstream-sdk",
    "doodstream_sdk",
    "io.github.msolimanacc:doodstream-sdk-kotlin",
    "DoodStreamSDK",
]


class OpenApiSpecTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.spec_path = REPO_ROOT / "spec" / "openapi.yaml"
        cls.doc = load_yaml(cls.spec_path)

    def test_version_servers_and_security_scheme(self):
        self.assertEqual(self.doc["openapi"], "3.1.0")
        self.assertEqual(self.doc["servers"][0]["url"], "https://doodapi.co/api")
        sec = self.doc["components"]["securitySchemes"]["apiKeyQuery"]
        self.assertEqual(sec, {"type": "apiKey", "in": "query", "name": "key", "description": sec["description"]})
        self.assertEqual(self.doc["security"], [{"apiKeyQuery": []}])

    def test_exact_21_unique_operations_and_curl_samples(self):
        found = {}
        for path, item in self.doc["paths"].items():
            for method, op in item.items():
                if method not in {"get", "post", "put", "delete", "patch"}:
                    continue
                op_id = op["operationId"]
                self.assertNotIn(op_id, found, f"Duplicate operationId: {op_id}")
                found[op_id] = (path, method, op["tags"][0])
                samples = op.get("x-codeSamples", [])
                self.assertTrue(any(s.get("lang") == "shell" and s["source"]["$ref"] == f"./snippets/curl/{op_id}.sh" for s in samples), op_id)
        self.assertEqual(found, EXPECTED_OPS)

    def test_all_internal_and_external_refs_resolve(self):
        refs = collect_refs(self.doc)
        self.assertGreater(len(refs), 21)
        for ref in refs:
            if ref.startswith("#/"):
                resolve_json_pointer(self.doc, ref)
            else:
                target = (self.spec_path.parent / ref).resolve()
                self.assertTrue(target.is_file(), f"Broken external $ref: {ref} -> {target}")
                self.assertGreater(target.stat().st_size, 0, f"Empty snippet: {target}")

    def test_upload_local_file_uses_dynamic_server_override_and_multipart(self):
        op = self.doc["paths"]["/upload/{node}"]["post"]
        self.assertIn("servers", op)
        self.assertIn("{uploadServerOrigin}", op["servers"][0]["url"])
        mp = op["requestBody"]["content"]["multipart/form-data"]["schema"]
        self.assertEqual(set(mp["required"]), {"api_key", "file"})
        self.assertIn("fld_id", mp["properties"])

    def test_all_12_sdk_install_cards_and_coordinates_present(self):
        cards = self.doc["info"]["x-scalar-sdk-installation"]
        self.assertEqual(len(cards), 12)
        blob = "\n".join(c["description"] for c in cards)
        for coord in EXPECTED_COORDINATES:
            self.assertIn(coord, blob)

    def test_yaml_preserves_string_types_on_quirk_examples(self):
        rl_ex = self.doc["components"]["responses"]["RateLimited"]["content"]["application/json"]["example"]
        self.assertIs(type(rl_ex["status"]), str)
        self.assertEqual(rl_ex["status"], "429")
        ren_ex = self.doc["components"]["schemas"]["BooleanStringResultResponse"]["properties"]["result"]["examples"][0]
        self.assertIs(type(ren_ex), str)
        self.assertEqual(ren_ex, "true")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `python3 -m unittest spec/tests/test_openapi.py -v`
Expected: FAIL with `FileNotFoundError` / `ruby` read error for missing `spec/openapi.yaml`

- [ ] **Step 3: Author `spec/openapi.yaml`, 21 `spec/snippets/curl/<operationId>.sh` files, and `spec/snippets/README.md`**

Key details required in `spec/openapi.yaml`:
- Quote all stringly-typed quirk values (`"429"`, `"true"`, `"0"`, `"1"`, `"2017-08-11 04:30:07"`, `"0.00000"`, `"unlimited"`).
- Document all 3 zero-network Embed Extras URL builders (`buildRemoteSplashUrl`, `buildRemoteSubtitlesUrl`, `buildRemoteSubtitleJsonUrl`) and `buildEmbedUrl` (plus rate limit 10 req/s and base URLs `https://doodapi.co/api` / `https://dood.so`) in `info.description`.
- Model `AccountInfo.premim_expire` (with note about `premium_expire` fallback), `AccountInfo.storage_left` as `oneOf: [integer, string]`, `AccountStatsResponse.result` as `oneOf: [array, object]`, `EnvelopeStatus` as `oneOf: [integer, string]`, `BooleanStringResultResponse` (`"true"` / `boolean`), `FolderListResponse` (`files` optional/nullable for `only_folders=1`), `FileListItem` including `"public"`, and `SearchVideosResponse.result` as `oneOf: [array, string]`.
- Include all 12 `info.x-scalar-sdk-installation` entries with exact coordinates and Jan 2027 install commands (`dotnet add package DoodStream.Sdk`, `npm install @msolimanacc/doodstream-sdk`, `pip install doodstream-sdk` / `uv add doodstream-sdk`, `go get github.com/msolimanacc/DoodStream/sdks/go`, Maven/Gradle `io.github.msolimanacc:doodstream-sdk`, `composer require msolimanacc/doodstream-sdk`, `cargo add doodstream-sdk`, `gem install doodstream-sdk`, `{:doodstream_sdk, "~> 1.0"}`, KMP Gradle `io.github.msolimanacc:doodstream-sdk-kotlin`, SwiftPM `DoodStreamSDK`, `dart pub add doodstream_sdk`).
- Note `spec/snippets/README.md` documents the `./snippets/<lang>/<operationId>.<ext>` convention used by Milestones 2–4 as each SDK lands.
- Note `spec/snippets/curl/uploadLocalFile.sh` performs the two-step upload flow (`GET /upload/server` then `POST "$UPLOAD_SERVER_URL?$DOODSTREAM_API_KEY" -F "api_key=$DOODSTREAM_API_KEY" -F "file=@video.mp4"`).

- [ ] **Step 4: Run test to verify it passes**

Run: `python3 -m unittest spec/tests/test_openapi.py -v`
Expected: PASS (6 tests OK)

- [ ] **Step 5: Commit**

```bash
git add spec/openapi.yaml spec/snippets/ spec/tests/test_openapi.py
git commit -m "feat(spec): add OpenAPI 3.1.0 spec and starter cURL snippets"
```

---

### Task 3: Long-Tail Codegen Configurations

**Files:**
- Create: `spec/codegen/openapitools.json`
- Create: `spec/codegen/kiota-config.json`
- Create: `spec/codegen/generate.sh`
- Create: `spec/codegen/README.md`
- Test: `spec/tests/test_codegen.py`

**Interfaces:**
- Consumes: `spec/openapi.yaml` (referenced as `../openapi.yaml` from `spec/codegen/`).
- Produces:
  - `spec/codegen/openapitools.json` — valid OpenAPI Generator CLI config pinning `generator-cli.version` and referencing `../openapi.yaml` via `spaces.doodstream` (or standard `inputSpec` profile).
  - `spec/codegen/kiota-config.json` — Kiota config referencing `../openapi.yaml`, `clientClassName: "DoodStreamApiClient"`, `clientNamespaceName: "DoodStream.Generated"`.
  - `spec/codegen/generate.sh` (executable `chmod +x`) — CLI usage `./spec/codegen/generate.sh <generator> <output-dir>`, where `<generator>` is any OpenAPI Generator name (e.g. `cpp-restsdk`, `scala-akka`, `ocaml`, `perl`) or `kiota:<lang>` (e.g. `kiota:CSharp`); validates arg count and tool presence before executing, exiting non-zero with an actionable install message if missing.
  - `spec/codegen/README.md` — Documents long-tail generation plus explicit warnings for (1) two-step dynamic-host upload `POST`, (2) upstream quirk normalizations (`status` string/int, `premim_expire`, `storage_left: "unlimited"`, `account/stats` `{}`, string `"true"`, `search/videos` polymorphic result, `public` field), (3) `429` retry/backoff, and (4) client-side Extras URL builders.

- [ ] **Step 1: Write the failing test `spec/tests/test_codegen.py`**

```python
import os
import subprocess
import sys
import unittest
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

from _helpers import REPO_ROOT, load_json  # noqa: E402

CODEGEN_DIR = REPO_ROOT / "spec" / "codegen"


class CodegenConfigTest(unittest.TestCase):
    def test_json_configs_reference_canonical_spec(self):
        ot = load_json(CODEGEN_DIR / "openapitools.json")
        self.assertIn("generator-cli", ot)
        spec_ref = ot["generator-cli"]["generators"]["doodstream"]["inputSpec"]
        self.assertEqual((CODEGEN_DIR / spec_ref).resolve(), (REPO_ROOT / "spec" / "openapi.yaml").resolve())

        kiota = load_json(CODEGEN_DIR / "kiota-config.json")
        self.assertEqual((CODEGEN_DIR / kiota["descriptionLocation"]).resolve(), (REPO_ROOT / "spec" / "openapi.yaml").resolve())
        self.assertEqual(kiota["clientClassName"], "DoodStreamApiClient")

    def test_generate_script_is_executable_valid_bash_and_validates_args(self):
        script = CODEGEN_DIR / "generate.sh"
        self.assertTrue(script.is_file())
        self.assertTrue(os.access(script, os.X_OK))
        syntax = subprocess.run(["bash", "-n", str(script)], capture_output=True, text=True)
        self.assertEqual(syntax.returncode, 0, syntax.stderr)
        bad = subprocess.run([str(script)], capture_output=True, text=True)
        self.assertNotEqual(bad.returncode, 0)
        self.assertIn("Usage:", bad.stderr + bad.stdout)

    def test_readme_documents_required_caveats(self):
        readme = (CODEGEN_DIR / "README.md").read_text(encoding="utf-8")
        for phrase in ["upload/server", "premim_expire", "unlimited", "Not enough reports data", "429", "Extras"]:
            self.assertIn(phrase, readme)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `python3 -m unittest spec/tests/test_codegen.py -v`
Expected: FAIL with missing `spec/codegen/openapitools.json`

- [ ] **Step 3: Implement `openapitools.json`, `kiota-config.json`, `generate.sh`, and `README.md`**

Create the four files in `spec/codegen/` matching the schemas and caveats above, and run `chmod +x spec/codegen/generate.sh`.

- [ ] **Step 4: Run tests to verify pass**

Run: `python3 -m unittest spec/tests/test_codegen.py -v && bash -n spec/codegen/generate.sh`
Expected: PASS (3 tests OK, exit code 0)

- [ ] **Step 5: Commit**

```bash
git add spec/codegen/ spec/tests/test_codegen.py
git commit -m "feat(spec): add OpenAPI Generator and Kiota long-tail configs"
```

---

### Task 4: Static Scalar UI Documentation

**Files:**
- Create: `docs/api/index.html`
- Create: `docs/api/README.md`
- Test: `spec/tests/test_scalar_docs.py`

**Interfaces:**
- Consumes: `spec/openapi.yaml` and `spec/snippets/` (staged alongside `index.html` at deploy time).
- Produces:
  - `docs/api/index.html` loading `https://cdn.jsdelivr.net/npm/@scalar/api-reference@1.89.0/esm.js` with `createApiReference('#app', { url: './openapi.yaml', theme: 'default', layout: 'modern', showDeveloperTools: 'never', agent: { disabled: true }, telemetry: false, hideTestRequestButton: true })`.
  - `docs/api/README.md` documenting local preview (copying `spec/openapi.yaml` and `spec/snippets/` into a temp dir), GitHub Pages deployment, why `hideTestRequestButton: true` is the default, and opt-in instructions for self-hosting Scalar's Go proxy (`projects/proxy-scalar-com`) with `proxyUrl`.

- [ ] **Step 1: Write the failing test `spec/tests/test_scalar_docs.py`**

```python
import re
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

from _helpers import REPO_ROOT, collect_refs, load_yaml  # noqa: E402

DOCS_DIR = REPO_ROOT / "docs" / "api"


class ScalarDocsTest(unittest.TestCase):
    def test_index_html_pins_scalar_version_and_safe_defaults(self):
        html = (DOCS_DIR / "index.html").read_text(encoding="utf-8")
        self.assertIn("https://cdn.jsdelivr.net/npm/@scalar/api-reference@1.89.0/esm.js", html)
        for setting in [
            "url: './openapi.yaml'",
            "theme: 'default'",
            "layout: 'modern'",
            "showDeveloperTools: 'never'",
            "disabled: true",
            "telemetry: false",
            "hideTestRequestButton: true",
        ]:
            self.assertIn(setting, html)
        self.assertIsNone(re.search(r"^\s*proxyUrl\s*:", html, re.MULTILINE))
        self.assertNotIn("api.scalar.com/request-proxy", html)

    def test_staged_pages_bundle_resolves_all_relative_refs(self):
        with tempfile.TemporaryDirectory() as tmp:
            site = Path(tmp) / "_site"
            site.mkdir()
            shutil.copy2(DOCS_DIR / "index.html", site / "index.html")
            shutil.copy2(REPO_ROOT / "spec" / "openapi.yaml", site / "openapi.yaml")
            shutil.copytree(REPO_ROOT / "spec" / "snippets", site / "snippets")

            staged_spec = load_yaml(site / "openapi.yaml")
            ext_refs = [r for r in collect_refs(staged_spec) if not r.startswith("#/")]
            self.assertGreaterEqual(len(ext_refs), 21)
            for ref in ext_refs:
                target = (site / ref).resolve()
                self.assertTrue(target.is_file(), f"Broken staged $ref: {ref}")
                self.assertTrue(str(target).startswith(str(site.resolve())))

    def test_readme_documents_self_hosted_scalar_proxy_opt_in(self):
        readme = (DOCS_DIR / "README.md").read_text(encoding="utf-8")
        self.assertIn("proxy-scalar-com", readme)
        self.assertIn("hideTestRequestButton", readme)
        self.assertIn("proxyUrl", readme)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `python3 -m unittest spec/tests/test_scalar_docs.py -v`
Expected: FAIL with `FileNotFoundError` for `docs/api/index.html`

- [ ] **Step 3: Implement `docs/api/index.html` and `docs/api/README.md`**

Create `docs/api/index.html` with the exact pinned ESM import and config above (no uncommented `proxyUrl`), and `docs/api/README.md` explaining local staged preview, credential safety, and self-hosted Scalar Go proxy setup.

- [ ] **Step 4: Run test to verify it passes**

Run: `python3 -m unittest spec/tests/test_scalar_docs.py -v`
Expected: PASS (3 tests OK)

- [ ] **Step 5: Commit**

```bash
git add docs/api/ spec/tests/test_scalar_docs.py
git commit -m "feat(docs): add static Scalar UI API reference and proxy guide"
```

---

### Task 5: Spec CI & GitHub Pages Deployment Workflows

**Files:**
- Create: `.github/workflows/ci-spec.yml`
- Create: `.github/workflows/docs-pages.yml`
- Test: `spec/tests/test_workflows.py`

**Interfaces:**
- Consumes: `spec/tests/`, `spec/openapi.yaml`, `spec/snippets/`, `docs/api/index.html`.
- Produces:
  - `.github/workflows/ci-spec.yml`: triggers on `push`/`pull_request` touching `spec/**`, `docs/api/**`, `README.md`, or `.github/workflows/ci-spec.yml`; `permissions: { contents: read }`; runs `python3 -m unittest discover -s spec/tests -v` and `npx --yes @redocly/cli lint spec/openapi.yaml`.
  - `.github/workflows/docs-pages.yml`: triggers on `push` to `master` touching `docs/api/**`, `spec/openapi.yaml`, `spec/snippets/**`, or `.github/workflows/docs-pages.yml` plus `workflow_dispatch`; minimal permissions `contents: read`, `pages: write`, `id-token: write`; stages `docs/api/index.html` → `_site/index.html`, `spec/openapi.yaml` → `_site/openapi.yaml`, `spec/snippets/` → `_site/snippets/`, verifies every external `$ref` exists inside `_site/` before calling `actions/upload-pages-artifact` and `actions/deploy-pages`.

- [ ] **Step 1: Write the failing test `spec/tests/test_workflows.py`**

```python
import sys
import unittest
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

from _helpers import REPO_ROOT, load_yaml  # noqa: E402

WF_DIR = REPO_ROOT / ".github" / "workflows"


class WorkflowsTest(unittest.TestCase):
    def test_ci_spec_workflow_runs_unittest_and_redocly(self):
        wf = load_yaml(WF_DIR / "ci-spec.yml")
        self.assertEqual(wf["permissions"], {"contents": "read"})
        runs = "\n".join(step.get("run", "") for job in wf["jobs"].values() for step in job["steps"])
        self.assertIn("python3 -m unittest discover -s spec/tests", runs)
        self.assertIn("@redocly/cli", runs)
        self.assertIn("spec/openapi.yaml", runs)

    def test_docs_pages_workflow_stages_flat_bundle_with_minimal_permissions(self):
        wf = load_yaml(WF_DIR / "docs-pages.yml")
        self.assertEqual(wf["permissions"], {"contents": "read", "pages": "write", "id-token": "write"})
        all_steps = [step for job in wf["jobs"].values() for step in job["steps"]]
        runs = "\n".join(step.get("run", "") for step in all_steps)
        uses = [step.get("uses", "") for step in all_steps]
        self.assertIn("_site/index.html", runs)
        self.assertIn("_site/openapi.yaml", runs)
        self.assertIn("_site/snippets", runs)
        self.assertNotIn("_site/spec/snippets", runs)
        self.assertTrue(any(u.startswith("actions/upload-pages-artifact@") for u in uses))
        self.assertTrue(any(u.startswith("actions/deploy-pages@") for u in uses))
```

- [ ] **Step 2: Run test to verify it fails**

Run: `python3 -m unittest spec/tests/test_workflows.py -v`
Expected: FAIL with missing `.github/workflows/ci-spec.yml`

- [ ] **Step 3: Implement `.github/workflows/ci-spec.yml` and `.github/workflows/docs-pages.yml`**

Author both YAML workflows matching the exact permissions, triggers, staging layout, and pre-deploy `$ref` smoke check (using `ruby -ryaml` + Python or a short inline `python3` check over `_site/openapi.yaml`).

- [ ] **Step 4: Run test to verify it passes**

Run: `python3 -m unittest spec/tests/test_workflows.py -v`
Expected: PASS (2 tests OK)

- [ ] **Step 5: Commit**

```bash
git add .github/workflows/ci-spec.yml .github/workflows/docs-pages.yml spec/tests/test_workflows.py
git commit -m "ci(spec): add OpenAPI validation and Scalar Pages workflows"
```

---

### Task 6: Multi-Language Root Hub README & Full Suite Check

**Files:**
- Modify: `README.md`
- Test: `spec/tests/test_readme.py`

**Interfaces:**
- Consumes: Finalized coordinates and milestone roadmap from Spec §6 and §8.
- Produces: Root `README.md` documenting all 12 first-class SDKs (with exact package coordinates, verified Jan 2027 LTS/stable targets, and milestone status — Milestone 1 complete, Milestones 2–4 planned), Clean Architecture overview, complete API coverage (21 HTTP ops + 3 Extras builders + `buildEmbedUrl`), relative links to `docs/api/index.html`, `docs/api/README.md`, `spec/openapi.yaml`, `spec/codegen/README.md`, `spec/fixtures/manifest.json`, and `docs/superpowers/specs/2027-01-01-doodstream-sdk-design.md`, plus a note preserving legacy C# v1.0.1 in `DoodStream/` until Milestone 2.

- [ ] **Step 1: Write the failing test `spec/tests/test_readme.py`**

```python
import re
import sys
import unittest
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

from _helpers import REPO_ROOT  # noqa: E402

REQUIRED_TOKENS = [
    "DoodStream.Sdk",
    "@msolimanacc/doodstream-sdk",
    "doodstream-sdk",
    "github.com/msolimanacc/DoodStream/sdks/go",
    "io.github.msolimanacc:doodstream-sdk",
    "msolimanacc/doodstream-sdk",
    "doodstream_sdk",
    "io.github.msolimanacc:doodstream-sdk-kotlin",
    "DoodStreamSDK",
    "spec/openapi.yaml",
    "docs/api/index.html",
    "spec/codegen/README.md",
    "21",
]


class ReadmeTest(unittest.TestCase):
    def test_readme_contains_all_sdk_coordinates_and_valid_local_links(self):
        readme = (REPO_ROOT / "README.md").read_text(encoding="utf-8")
        for token in REQUIRED_TOKENS:
            self.assertIn(token, readme)
        links = re.findall(r"\]\(([^)#]+)(?:#[^)]*)?\)", readme)
        local_links = [l for l in links if not l.startswith(("http://", "https://", "mailto:"))]
        self.assertGreaterEqual(len(local_links), 5)
        for rel in local_links:
            self.assertTrue((REPO_ROOT / rel).exists(), f"Broken README link: {rel}")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `python3 -m unittest spec/tests/test_readme.py -v`
Expected: FAIL because legacy `README.md` lacks `@msolimanacc/doodstream-sdk` and new links

- [ ] **Step 3: Rewrite `README.md` as the multi-language SDK hub**

Keep the existing logo image if desired, replace the v1-only C# usage guide with the clean multi-language hub, SDK support matrix (all 12 SDKs + React Native / Expo note under TypeScript), architecture diagram, API coverage table, links to Scalar UI / OpenAPI spec / fixtures / codegen / design spec, verification command (`python3 -m unittest discover -s spec/tests -v`), and legacy v1.0.1 transition note (leaving `DoodStream/`, `DoodStream.Console/`, and `DoodStream.sln` untouched).

- [ ] **Step 4: Run full Milestone 1 test discovery to verify everything passes**

Run: `python3 -m unittest discover -s spec/tests -v`
Expected: PASS (19 tests OK, exit code 0)

- [ ] **Step 5: Commit**

```bash
git add README.md spec/tests/test_readme.py
git commit -m "docs: rewrite root README as multi-language SDK hub"
```

---

## Self-Review Summary

- **Spec coverage:** Every Milestone 1 deliverable in Spec §8.2 is mapped to a task — `spec/openapi.yaml` (Task 2), `spec/fixtures/` (Task 1), starter `spec/snippets/` (Task 2), `spec/codegen/` (Task 3), `docs/api/index.html` & `docs/api/README.md` (Task 4), `ci-spec.yml` & `docs-pages.yml` (Task 5), and root `README.md` (Task 6). Legacy C# files remain untouched until Milestone 2.
- **Type & ID consistency:** All 21 `operationId`s, 33 fixture filenames, 12 package coordinates, and `_helpers.py` functions match verbatim across Tasks 1–6.
- **Review Focus coverage:** All 5 failure modes are pinned by explicit assertions in Tasks 1, 2, 4, and 5.
- **Proportion:** Plan specifies exact filenames, interfaces, constraints, and test assertions without dumping raw YAML/JSON transcripts.
