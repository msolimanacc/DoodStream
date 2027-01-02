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

    def test_ci_sdks_workflow_covers_extended_backend_lts_matrix(self):
        wf_path = WF_DIR / "ci-sdks.yml"
        self.assertTrue(wf_path.is_file(), f"Missing workflow: {wf_path}")
        raw = wf_path.read_text(encoding="utf-8")
        self.assertIn('\n"on":\n', raw)
        wf = load_yaml(wf_path)
        self.assertEqual(wf["name"], "SDK CI")
        self.assertEqual(wf["permissions"], {"contents": "read"})
        jobs = wf["jobs"]

        for job_name in ("csharp", "typescript", "python", "go", "java", "php", "rust", "ruby", "elixir"):
            self.assertIn(job_name, jobs, f"Missing CI job: {job_name}")

        java = jobs["java"]
        self.assertEqual([str(v) for v in java["strategy"]["matrix"]["java-version"]], ["21", "25"])
        self.assertFalse(java["strategy"]["fail-fast"])
        setup_java = next(s for s in java["steps"] if s.get("uses", "").startswith("actions/setup-java@"))
        self.assertEqual(setup_java["uses"], "actions/setup-java@v4")
        self.assertEqual(setup_java["with"]["distribution"], "temurin")
        self.assertEqual(setup_java["with"]["cache"], "maven")
        self.assertEqual(setup_java["with"]["cache-dependency-path"], "sdks/java/pom.xml")
        java_runs = "\n".join(s.get("run", "") for s in java["steps"])
        self.assertIn("mvn -f sdks/java/pom.xml -B test", java_runs)

        php = jobs["php"]
        self.assertEqual([str(v) for v in php["strategy"]["matrix"]["php-version"]], ["8.4", "8.5", "8.6"])
        self.assertFalse(php["strategy"]["fail-fast"])
        setup_php = next(s for s in php["steps"] if s.get("uses", "").startswith("shivammathur/setup-php@"))
        self.assertEqual(setup_php["uses"], "shivammathur/setup-php@v2")
        php_runs = "\n".join(s.get("run", "") for s in php["steps"])
        self.assertIn(
            "composer --working-dir=sdks/php install --no-interaction --prefer-dist && composer --working-dir=sdks/php test",
            php_runs,
        )

        rust = jobs["rust"]
        self.assertEqual([str(v) for v in rust["strategy"]["matrix"]["rust-version"]], ["1.85.0", "stable"])
        self.assertFalse(rust["strategy"]["fail-fast"])
        setup_rust = next(s for s in rust["steps"] if s.get("uses", "").startswith("dtolnay/rust-toolchain@"))
        self.assertEqual(setup_rust["uses"], "dtolnay/rust-toolchain@master")
        self.assertEqual(setup_rust["with"]["toolchain"], "${{ matrix.rust-version }}")
        self.assertEqual(setup_rust["with"]["components"], "clippy")
        rust_runs = "\n".join(s.get("run", "") for s in rust["steps"])
        self.assertIn(
            "cargo clippy --manifest-path sdks/rust/Cargo.toml --all-targets -- -D warnings && cargo test --manifest-path sdks/rust/Cargo.toml",
            rust_runs,
        )

        ruby = jobs["ruby"]
        self.assertEqual([str(v) for v in ruby["strategy"]["matrix"]["ruby-version"]], ["3.4", "4.0", "4.1"])
        self.assertFalse(ruby["strategy"]["fail-fast"])
        self.assertEqual(ruby["defaults"]["run"]["working-directory"], "sdks/ruby")
        setup_ruby = next(s for s in ruby["steps"] if s.get("uses", "").startswith("ruby/setup-ruby@"))
        self.assertEqual(setup_ruby["uses"], "ruby/setup-ruby@v1")
        self.assertEqual(setup_ruby["with"]["working-directory"], "sdks/ruby")
        self.assertIs(setup_ruby["with"]["bundler-cache"], False)
        ruby_runs = "\n".join(s.get("run", "") for s in ruby["steps"])
        self.assertIn("bundle install && bundle exec rspec", ruby_runs)

        elixir = jobs["elixir"]
        self.assertEqual(
            [
                {"elixir": str(entry["elixir"]), "otp": str(entry["otp"])}
                for entry in elixir["strategy"]["matrix"]["include"]
            ],
            [
                {"elixir": "1.18", "otp": "27"},
                {"elixir": "1.20", "otp": "28"},
                {"elixir": "1.20", "otp": "29"},
            ],
        )
        self.assertFalse(elixir["strategy"]["fail-fast"])
        self.assertEqual(elixir["defaults"]["run"]["working-directory"], "sdks/elixir")
        setup_beam = next(s for s in elixir["steps"] if s.get("uses", "").startswith("erlef/setup-beam@"))
        self.assertEqual(setup_beam["uses"], "erlef/setup-beam@v1")
        self.assertEqual(setup_beam["with"]["otp-version"], "${{ matrix.otp }}")
        self.assertEqual(setup_beam["with"]["elixir-version"], "${{ matrix.elixir }}")
        elixir_runs = "\n".join(s.get("run", "") for s in elixir["steps"])
        self.assertIn("mix local.hex --force && mix local.rebar --force && mix deps.get && mix test", elixir_runs)

    def test_ci_sdks_workflow_covers_native_mobile_matrix(self):
        wf_path = WF_DIR / "ci-sdks.yml"
        self.assertTrue(wf_path.is_file(), f"Missing workflow: {wf_path}")
        raw = wf_path.read_text(encoding="utf-8")
        self.assertIn('\n"on":\n', raw)
        wf = load_yaml(wf_path)
        self.assertEqual(wf["name"], "SDK CI")
        self.assertEqual(wf["permissions"], {"contents": "read"})
        jobs = wf["jobs"]

        expected_jobs = (
            "csharp",
            "typescript",
            "python",
            "go",
            "java",
            "php",
            "rust",
            "ruby",
            "elixir",
            "kotlin-jvm-android",
            "kotlin-apple",
            "swift-linux",
            "swift-apple",
            "dart",
        )
        self.assertEqual(len(jobs), 14, f"Expected 14 CI jobs covering 12 SDKs, got {len(jobs)}: {list(jobs)}")
        for job_name in expected_jobs:
            self.assertIn(job_name, jobs, f"Missing CI job: {job_name}")

        kotlin_jvm_android = jobs["kotlin-jvm-android"]
        self.assertEqual(kotlin_jvm_android["runs-on"], "ubuntu-latest")
        self.assertEqual(kotlin_jvm_android["defaults"]["run"]["working-directory"], "sdks/kotlin")
        kja_java = next(s for s in kotlin_jvm_android["steps"] if s.get("uses", "").startswith("actions/setup-java@"))
        self.assertEqual(kja_java["uses"], "actions/setup-java@v4")
        self.assertEqual(kja_java["with"]["distribution"], "temurin")
        self.assertEqual(str(kja_java["with"]["java-version"]), "21")
        kja_runs = "\n".join(s.get("run", "") for s in kotlin_jvm_android["steps"])
        self.assertIn("./gradlew jvmTest testAndroidHostTest --no-daemon", kja_runs)
        self.assertIn("timeout-minutes", kotlin_jvm_android)

        kotlin_apple = jobs["kotlin-apple"]
        self.assertEqual(kotlin_apple["runs-on"], "macos-latest")
        self.assertEqual(kotlin_apple["defaults"]["run"]["working-directory"], "sdks/kotlin")
        ka_java = next(s for s in kotlin_apple["steps"] if s.get("uses", "").startswith("actions/setup-java@"))
        self.assertEqual(ka_java["uses"], "actions/setup-java@v4")
        self.assertEqual(ka_java["with"]["distribution"], "temurin")
        self.assertEqual(str(ka_java["with"]["java-version"]), "21")
        ka_runs = "\n".join(s.get("run", "") for s in kotlin_apple["steps"])
        self.assertIn("./gradlew macosArm64Test iosSimulatorArm64Test compileKotlinIosArm64 --no-daemon", ka_runs)
        self.assertIn("timeout-minutes", kotlin_apple)

        swift_linux = jobs["swift-linux"]
        self.assertEqual(swift_linux["runs-on"], "ubuntu-latest")
        self.assertEqual(swift_linux["defaults"]["run"]["working-directory"], "sdks/swift")
        sl_swift = next(s for s in swift_linux["steps"] if s.get("uses", "").startswith("swift-actions/setup-swift@"))
        self.assertEqual(sl_swift["uses"], "swift-actions/setup-swift@v3")
        self.assertEqual(str(sl_swift["with"]["swift-version"]), "6.4")
        self.assertIs(sl_swift["with"]["skip-verify-signature"], True)
        sl_runs = "\n".join(s.get("run", "") for s in swift_linux["steps"])
        self.assertIn("swift --version && swift test", sl_runs)

        swift_apple = jobs["swift-apple"]
        self.assertEqual(swift_apple["runs-on"], "macos-latest")
        self.assertEqual(swift_apple["defaults"]["run"]["working-directory"], "sdks/swift")
        sa_uses = [s.get("uses", "") for s in swift_apple["steps"]]
        self.assertFalse(any(u.startswith("swift-actions/setup-swift@") for u in sa_uses))
        sa_runs = "\n".join(s.get("run", "") for s in swift_apple["steps"])
        self.assertIn("swift --version && swift test", sa_runs)

        dart = jobs["dart"]
        self.assertEqual(dart["runs-on"], "ubuntu-latest")
        self.assertEqual(dart["defaults"]["run"]["working-directory"], "sdks/dart")
        self.assertEqual([str(v) for v in dart["strategy"]["matrix"]["dart"]], ["3.14", "stable"])
        self.assertFalse(dart["strategy"]["fail-fast"])
        setup_dart = next(s for s in dart["steps"] if s.get("uses", "").startswith("dart-lang/setup-dart@"))
        self.assertEqual(setup_dart["uses"], "dart-lang/setup-dart@v1")
        self.assertEqual(setup_dart["with"]["sdk"], "${{ matrix.dart }}")
        dart_runs = "\n".join(s.get("run", "") for s in dart["steps"])
        self.assertIn("dart pub get && dart analyze --fatal-infos && dart test", dart_runs)
