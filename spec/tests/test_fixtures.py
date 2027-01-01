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
        actual_files = {p.name for p in FIXTURES_DIR.iterdir() if p.name != "manifest.json"}
        self.assertEqual(actual_files, names, "Orphan or missing files in spec/fixtures/")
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
