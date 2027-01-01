import sys
import unittest
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

from _helpers import REPO_ROOT, collect_refs, load_json, load_yaml, resolve_json_pointer  # noqa: E402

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
                self.assertTrue(
                    any(
                        s.get("lang") == "shell"
                        and s["source"]["$ref"] == f"./snippets/curl/{op_id}.sh"
                        for s in samples
                    ),
                    op_id,
                )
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
        self.assertEqual(op.get("security"), [])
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

    def test_curl_snippets_use_env_var_and_matching_paths(self):
        curl_dir = REPO_ROOT / "spec" / "snippets" / "curl"
        files = {p.name for p in curl_dir.glob("*.sh")}
        self.assertEqual(files, {f"{op_id}.sh" for op_id in EXPECTED_OPS})
        for op_id, (path, _method, _tag) in EXPECTED_OPS.items():
            text = (curl_dir / f"{op_id}.sh").read_text(encoding="utf-8")
            self.assertIn("DOODSTREAM_API_KEY", text, op_id)
            if op_id == "uploadLocalFile":
                self.assertIn("$UPLOAD_SERVER_URL?$DOODSTREAM_API_KEY", text)
                self.assertIn("https://doodapi.co/api/upload/server", text)
                self.assertIn("api_key=$DOODSTREAM_API_KEY", text)
                self.assertIn("file=@video.mp4", text)
            else:
                self.assertIn(f"https://doodapi.co/api{path}", text, op_id)

    def test_manifest_operation_ids_match_spec(self):
        manifest = load_json(REPO_ROOT / "spec" / "fixtures" / "manifest.json")
        manifest_ops = {e["operationId"] for e in manifest["fixtures"] if e["operationId"] is not None}
        spec_ops = {
            op["operationId"]
            for item in self.doc["paths"].values()
            for method, op in item.items()
            if method in {"get", "post", "put", "delete", "patch"}
        }
        self.assertEqual(manifest_ops, spec_ops)
