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
