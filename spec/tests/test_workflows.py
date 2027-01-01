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
        self.assertTrue(any(u.startswith("actions/setup-node@") for u in uses))
        self.assertIn("python3 -m unittest discover -s spec/tests", runs)
        self.assertIn("@redocly/cli", runs)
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
        self.assertTrue(any(u.startswith("actions/checkout@") for u in uses))
        self.assertTrue(any(u.startswith("actions/configure-pages@") for u in uses))
        self.assertTrue(any(u.startswith("actions/upload-pages-artifact@") for u in uses))
        self.assertTrue(any(u.startswith("actions/deploy-pages@") for u in uses))
