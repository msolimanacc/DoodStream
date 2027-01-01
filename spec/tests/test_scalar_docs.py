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
            self.assertEqual(len(ext_refs), 105)
            snippets_root = (site / "snippets").resolve()
            for ref in ext_refs:
                target = (site / ref).resolve()
                self.assertTrue(target.is_file(), f"Broken staged $ref: {ref}")
                self.assertTrue(str(target).startswith(str(snippets_root)), f"Ref escapes snippets/: {ref}")
                content = target.read_text(encoding="utf-8")
                self.assertGreater(len(content.strip()), 0, f"Empty staged snippet: {ref}")
                self.assertIn("DOODSTREAM_API_KEY", content, f"Missing DOODSTREAM_API_KEY in staged snippet: {ref}")

    def test_readme_documents_self_hosted_scalar_proxy_opt_in(self):
        readme = (DOCS_DIR / "README.md").read_text(encoding="utf-8")
        self.assertIn("proxy-scalar-com", readme)
        self.assertIn("hideTestRequestButton", readme)
        self.assertIn("proxyUrl", readme)
