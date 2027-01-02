import re
import subprocess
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

EXPECTED_SNIPPET_SPECS = [
    ("shell", "cURL", "curl", ".sh"),
    ("csharp", "C#", "csharp", ".cs"),
    ("typescript", "TypeScript", "typescript", ".ts"),
    ("python", "Python", "python", ".py"),
    ("go", "Go", "go", ".go"),
    ("java", "Java", "java", ".java"),
    ("php", "PHP", "php", ".php"),
    ("rust", "Rust", "rust", ".rs"),
    ("ruby", "Ruby", "ruby", ".rb"),
    ("elixir", "Elixir", "elixir", ".ex"),
    ("kotlin", "Kotlin", "kotlin", ".kt"),
    ("swift", "Swift", "swift", ".swift"),
    ("dart", "Dart", "dart", ".dart"),
]

SECRET_PATTERNS = [
    re.compile(r"""(?i)(?:api[_-]?key|apikey)\s*[:=]\s*["'][A-Za-z0-9_-]{12,}["']"""),
    re.compile(r"""(?i)(?:NewClient|DoodStreamClient)\(\s*["'][A-Za-z0-9_-]{12,}["']"""),
    re.compile(r"""\b(?:[0-9]{5,}[a-zA-Z0-9]{10,}|[0-9a-fA-F]{32,})\b"""),
]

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

    def test_no_duplicate_yaml_keys(self):
        ruby_check = r"""
require 'psych'
def check_node(node, path)
  if node.is_a?(Psych::Nodes::Mapping)
    seen = {}
    node.children.each_slice(2) do |k, v|
      key_val = k.respond_to?(:value) ? k.value : k.to_s
      if seen.key?(key_val)
        abort "Duplicate YAML key '#{key_val}' at #{path} (lines #{seen[key_val]} and #{k.start_line + 1})"
      end
      seen[key_val] = k.start_line + 1
      check_node(v, "#{path}.#{key_val}")
    end
  elsif node.is_a?(Psych::Nodes::Sequence)
    node.children.each_with_index { |child, i| check_node(child, "#{path}[#{i}]") }
  elsif node.is_a?(Psych::Nodes::Document)
    check_node(node.root, path)
  end
end
tree = Psych.parse_file(ARGV[0])
check_node(tree, '$')
"""
        proc = subprocess.run(
            ["ruby", "-e", ruby_check, str(self.spec_path)],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr or proc.stdout)

    def test_exact_21_unique_operations_and_all_13_code_samples(self):
        expected_langs = {lang for lang, _label, _folder, _ext in EXPECTED_SNIPPET_SPECS}
        found = {}
        for path, item in self.doc["paths"].items():
            for method, op in item.items():
                if method not in {"get", "post", "put", "delete", "patch"}:
                    continue
                op_id = op["operationId"]
                self.assertNotIn(op_id, found, f"Duplicate operationId: {op_id}")
                found[op_id] = (path, method, op["tags"][0])
                samples = op.get("x-codeSamples", [])
                langs = [s.get("lang") for s in samples]
                self.assertEqual(set(langs), expected_langs, f"{op_id}: {langs}")
                self.assertEqual(len(langs), len(expected_langs), f"Duplicate langs on {op_id}: {langs}")
                for lang, label, folder, ext in EXPECTED_SNIPPET_SPECS:
                    self.assertTrue(
                        any(
                            s.get("lang") == lang
                            and s.get("label") == label
                            and s["source"]["$ref"] == f"./snippets/{folder}/{op_id}{ext}"
                            for s in samples
                        ),
                        f"Missing or mismatched {lang} sample on {op_id}",
                    )
        self.assertEqual(found, EXPECTED_OPS)

    def test_all_internal_and_external_refs_resolve(self):
        refs = collect_refs(self.doc)
        ext_refs = [r for r in refs if not r.startswith("#/")]
        self.assertEqual(len(ext_refs), len(EXPECTED_OPS) * len(EXPECTED_SNIPPET_SPECS))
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
        langs = {c["lang"] for c in cards}
        self.assertIn("typescript", langs)
        self.assertNotIn("node", langs)
        for lang in ("csharp", "typescript", "python", "go", "java", "php", "rust", "ruby", "elixir", "kotlin", "swift", "dart"):
            self.assertIn(lang, langs)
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

    def test_all_snippets_use_env_var_and_no_secret_literals(self):
        for lang, _label, folder, ext in EXPECTED_SNIPPET_SPECS:
            snippet_dir = REPO_ROOT / "spec" / "snippets" / folder
            self.assertTrue(snippet_dir.is_dir(), f"Missing snippet dir: {snippet_dir}")
            files = {p.name for p in snippet_dir.glob(f"*{ext}")}
            self.assertEqual(files, {f"{op_id}{ext}" for op_id in EXPECTED_OPS}, f"Mismatch in {folder}/")
            for op_id, (path, _method, _tag) in EXPECTED_OPS.items():
                text = (snippet_dir / f"{op_id}{ext}").read_text(encoding="utf-8")
                self.assertGreater(len(text.strip()), 0, f"{folder}/{op_id}{ext} is empty")
                self.assertIn("DOODSTREAM_API_KEY", text, f"{folder}/{op_id}{ext}")
                for pattern in SECRET_PATTERNS:
                    self.assertIsNone(
                        pattern.search(text),
                        f"Potential secret literal in {folder}/{op_id}{ext}: {pattern.pattern}",
                    )
                if lang == "shell":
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

    def test_snippets_readme_documents_milestone_4(self):
        readme = (REPO_ROOT / "spec" / "snippets" / "README.md").read_text(encoding="utf-8")
        for token in (
            "`java/`", "`php/`", "`rust/`", "`ruby/`", "`elixir/`",
            "`.java`", "`.php`", "`.rs`", "`.rb`", "`.ex`",
            "`kotlin/`", "`swift/`", "`dart/`",
            "`.kt`", "`.swift`", "`.dart`",
            "273",
        ):
            self.assertIn(token, readme)
        milestone_3_line = next(
            (line for line in readme.splitlines() if line.startswith("| Milestone 3 |")),
            "",
        )
        self.assertIn("Complete", milestone_3_line)
        self.assertNotIn("`.exs`", milestone_3_line)
        milestone_4_line = next(
            (line for line in readme.splitlines() if line.startswith("| Milestone 4 |")),
            "",
        )
        self.assertIn("Complete", milestone_4_line)
        self.assertIn("63 snippets", milestone_4_line)
