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
        triggers = wf.get("on") or wf.get("true")
        self.assertIsInstance(triggers, dict)
        for event in ("push", "pull_request"):
            self.assertIn(event, triggers)
            paths = triggers[event]["paths"]
            for expected_path in ("spec/**", "docs/api/**", "README.md", ".github/workflows/ci-spec.yml"):
                self.assertIn(expected_path, paths)

        all_steps = [step for job in wf["jobs"].values() for step in job["steps"]]
        runs = "\n".join(step.get("run", "") for step in all_steps)
        uses = [step.get("uses", "") for step in all_steps]
        self.assertTrue(any(u.startswith("actions/checkout@") for u in uses))
        setup_node = next(step for step in all_steps if step.get("uses", "").startswith("actions/setup-node@"))
        self.assertEqual(str(setup_node["with"]["node-version"]), "24")
        self.assertIn("python3 -m unittest discover -s spec/tests", runs)
        self.assertIn("@redocly/cli@2", runs)
        self.assertIn("spec/openapi.yaml", runs)

    def test_docs_pages_workflow_stages_flat_bundle_with_minimal_permissions(self):
        wf = load_yaml(WF_DIR / "docs-pages.yml")
        self.assertEqual(wf["permissions"], {"contents": "read", "pages": "write", "id-token": "write"})
        triggers = wf.get("on") or wf.get("true")
        self.assertIsInstance(triggers, dict)
        self.assertIn("workflow_dispatch", triggers)
        push_cfg = triggers["push"]
        self.assertEqual(push_cfg["branches"], ["master"])
        for expected_path in (
            "docs/api/**",
            "spec/openapi.yaml",
            "spec/snippets/**",
            "spec/tests/_helpers.py",
            ".github/workflows/docs-pages.yml",
        ):
            self.assertIn(expected_path, push_cfg["paths"])

        all_steps = [step for job in wf["jobs"].values() for step in job["steps"]]
        runs = "\n".join(step.get("run", "") for step in all_steps)
        uses = [step.get("uses", "") for step in all_steps]
        self.assertIn("_site/index.html", runs)
        self.assertIn("_site/openapi.yaml", runs)
        self.assertIn("_site/snippets", runs)
        self.assertNotIn("_site/spec/snippets", runs)
        self.assertIn("$ref", runs)
        self.assertIn('split("#", 1)[0]', runs)
        self.assertLess(runs.index("is_relative_to(site)"), runs.index("is_file()"))
        self.assertTrue(any(u.startswith("actions/checkout@") for u in uses))
        self.assertTrue(any(u.startswith("actions/configure-pages@") for u in uses))
        self.assertTrue(any(u.startswith("actions/upload-pages-artifact@") for u in uses))
        self.assertTrue(any(u.startswith("actions/deploy-pages@") for u in uses))

    def test_ci_sdks_workflow_covers_tier1_lts_matrix(self):
        wf_path = WF_DIR / "ci-sdks.yml"
        self.assertTrue(wf_path.is_file(), f"Missing workflow: {wf_path}")
        raw = wf_path.read_text(encoding="utf-8")
        self.assertIn('\n"on":\n', raw)
        wf = load_yaml(wf_path)
        self.assertEqual(wf["permissions"], {"contents": "read"})
        triggers = wf["on"]
        for event in ("push", "pull_request"):
            self.assertIn(event, triggers)
            paths = triggers[event]["paths"]
            for expected_path in ("sdks/**", "spec/fixtures/**", ".github/workflows/ci-sdks.yml"):
                self.assertIn(expected_path, paths)

        jobs = wf["jobs"]

        csharp = jobs["csharp"]
        self.assertEqual(csharp["strategy"]["matrix"]["dotnet"], ["10.0.x", "11.0.x"])
        self.assertEqual(csharp["env"]["DOTNET_ROLL_FORWARD"], "Major")
        csharp_runs = "\n".join(s.get("run", "") for s in csharp["steps"])
        self.assertIn("dotnet test sdks/csharp/DoodStream.Sdk.sln -c Release", csharp_runs)

        typescript = jobs["typescript"]
        self.assertEqual([str(v) for v in typescript["strategy"]["matrix"]["node"]], ["24", "26"])
        ts_runs = "\n".join(s.get("run", "") for s in typescript["steps"])
        for cmd in ("npm ci", "npm run build", "npm run typecheck", "npm test"):
            self.assertIn(cmd, ts_runs)

        python = jobs["python"]
        self.assertEqual([str(v) for v in python["strategy"]["matrix"]["python"]], ["3.12", "3.13", "3.14", "3.15"])
        py_runs = "\n".join(s.get("run", "") for s in python["steps"])
        self.assertIn("pytest -v", py_runs)

        go = jobs["go"]
        self.assertEqual([str(v) for v in go["strategy"]["matrix"]["go"]], ["1.26", "1.27"])
        go_runs = "\n".join(s.get("run", "") for s in go["steps"])
        self.assertIn("go vet ./...", go_runs)
        self.assertIn("go test -race -v ./...", go_runs)
