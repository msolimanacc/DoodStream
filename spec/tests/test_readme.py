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
