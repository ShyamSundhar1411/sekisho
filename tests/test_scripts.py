"""Unit tests for sekisho's scripts. Run with: python3 -m unittest discover -s tests"""

from __future__ import annotations

import contextlib
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
import unittest.mock
import zipfile
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent.parent / "scripts"
sys.path.insert(0, str(SCRIPTS))

import detect  # noqa: E402
import gate  # noqa: E402
import hygiene  # noqa: E402
import sarif_annotate  # noqa: E402
import wheel_modules  # noqa: E402


class GitRepo:
    """A throwaway git repository to run the scripts in."""

    def __init__(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)
        self._cwd = os.getcwd()

    def write(self, path: str, content: str | bytes) -> None:
        target = self.root / path
        target.parent.mkdir(parents=True, exist_ok=True)
        if isinstance(content, bytes):
            target.write_bytes(content)
        else:
            target.write_text(content)

    def __enter__(self) -> GitRepo:
        subprocess.run(["git", "init", "-q"], cwd=self.root, check=True)
        os.chdir(self.root)
        return self

    def __exit__(self, *exc: object) -> None:
        os.chdir(self._cwd)
        self._tmp.cleanup()

    def add(self) -> None:
        subprocess.run(["git", "add", "-A"], cwd=self.root, check=True)


class SatisfiesTest(unittest.TestCase):
    def test_lower_bound(self) -> None:
        self.assertFalse(detect.satisfies("3.10", ">=3.11"))
        self.assertTrue(detect.satisfies("3.11", ">=3.11"))
        self.assertTrue(detect.satisfies("3.11", ">=3.11.4"))

    def test_upper_bound(self) -> None:
        self.assertTrue(detect.satisfies("3.12", ">=3.9,<3.13"))
        self.assertFalse(detect.satisfies("3.13", ">=3.9,<3.13"))
        self.assertTrue(detect.satisfies("3.13", "<3.13.2"))

    def test_compatible_release(self) -> None:
        self.assertTrue(detect.satisfies("3.12", "~=3.11"))
        self.assertFalse(detect.satisfies("4.0", "~=3.11"))
        self.assertTrue(detect.satisfies("3.11", "~=3.11.2"))
        self.assertFalse(detect.satisfies("3.12", "~=3.11.2"))

    def test_wildcards(self) -> None:
        self.assertTrue(detect.satisfies("3.12", "==3.12.*"))
        self.assertFalse(detect.satisfies("3.13", "==3.12.*"))
        self.assertFalse(detect.satisfies("3.12", "!=3.12.*"))

    def test_poetry_constraints(self) -> None:
        self.assertEqual(detect.poetry_python("^3.10"), ">=3.10,<4")
        self.assertEqual(detect.poetry_python("~3.11"), ">=3.11,<3.12")
        self.assertEqual(detect.poetry_python(">=3.9,<4"), ">=3.9,<4")


class DetectTest(unittest.TestCase):
    def run_detect(self, repo: GitRepo, exclude: list[str] | None = None) -> dict:
        repo.add()
        with contextlib.redirect_stderr(io.StringIO()):
            return detect.detect(".", exclude or [], ["3.10", "3.11", "3.12", "3.13"])

    def test_monorepo(self) -> None:
        with GitRepo() as repo:
            repo.write("api/pyproject.toml", '[project]\nname = "api"\nrequires-python = ">=3.12"\n')
            repo.write("api/uv.lock", "")
            repo.write("svc/go.mod", "module example.com/svc\n")
            repo.write("svc/go.sum", "")
            repo.write("cli/Cargo.toml", '[package]\nname = "cli"\n')
            result = self.run_detect(repo)
        self.assertEqual([p["dir"] for p in result["python"]], ["api"])
        self.assertEqual([m["python"] for m in result["python-matrix"]], ["3.12", "3.13"])
        self.assertTrue(result["python"][0]["locked"])
        self.assertEqual(result["go"], [{"dir": "svc", "sum": True}])
        self.assertEqual(result["rust"], [{"dir": "cli", "locked": False}])

    def test_tool_only_pyproject_is_not_a_project(self) -> None:
        with GitRepo() as repo:
            repo.write("pyproject.toml", "[tool.ruff]\nline-length = 100\n")
            self.assertEqual(self.run_detect(repo)["python"], [])

    def test_poetry_project_uses_pip(self) -> None:
        with GitRepo() as repo:
            repo.write(
                "pyproject.toml",
                '[tool.poetry]\nname = "p"\n[tool.poetry.dependencies]\npython = "^3.11"\n',
            )
            result = self.run_detect(repo)
        self.assertEqual(result["python"][0]["manager"], "pip")
        self.assertEqual([m["python"] for m in result["python-matrix"]], ["3.11", "3.12", "3.13"])

    def test_workspace_members_fold_into_root(self) -> None:
        with GitRepo() as repo:
            repo.write("Cargo.toml", '[workspace]\nmembers = ["crates/*"]\n')
            repo.write("crates/a/Cargo.toml", '[package]\nname = "a"\n')
            repo.write("pyproject.toml", '[project]\nname = "root"\n[tool.uv.workspace]\nmembers = ["pkgs/*"]\n')
            repo.write("pkgs/b/pyproject.toml", '[project]\nname = "b"\n')
            result = self.run_detect(repo)
        self.assertEqual([c["dir"] for c in result["rust"]], ["."])
        self.assertEqual([p["dir"] for p in result["python"]], ["."])
        self.assertTrue(result["python"][0]["workspace"])

    def test_exclude_and_testdata(self) -> None:
        with GitRepo() as repo:
            repo.write("go.mod", "module example.com/m\n")
            repo.write("internal/testdata/mod/go.mod", "module example.com/t\n")
            repo.write("examples/demo/go.mod", "module example.com/demo\n")
            result = self.run_detect(repo, exclude=["examples"])
        self.assertEqual([m["dir"] for m in result["go"]], ["."])

    def test_lint_follows_pre_commit_and_mypy_config(self) -> None:
        with GitRepo() as repo:
            repo.write("pyproject.toml", '[project]\nname = "p"\n[tool.mypy]\nstrict = true\n')
            repo.write("src/p/__init__.py", "")
            without = self.run_detect(repo)["python-lint"]
            repo.write(".pre-commit-config.yaml", "repos: []\n")
            with_config = self.run_detect(repo)["python-lint"]
        self.assertTrue(without[0]["ruff"])
        self.assertEqual(without[0]["mypy-targets"], "src")
        self.assertFalse(with_config[0]["ruff"])
        self.assertTrue(with_config[0]["mypy"])

    def test_virtual_uv_project_is_tested_but_not_built(self) -> None:
        with GitRepo() as repo:
            repo.write("app/pyproject.toml", '[project]\nname = "app"\n[tool.uv]\npackage = false\n')
            repo.write("lib/pyproject.toml", '[project]\nname = "lib"\n')
            result = self.run_detect(repo)
        self.assertEqual([p["dir"] for p in result["python"]], ["app", "lib"])
        self.assertEqual([p["dir"] for p in result["python-build"]], ["lib"])

    def test_nothing_to_lint(self) -> None:
        with GitRepo() as repo:
            repo.write(".pre-commit-config.yaml", "repos: []\n")
            repo.write("pyproject.toml", '[project]\nname = "p"\n')
            self.assertEqual(self.run_detect(repo)["python-lint"], [])

    def test_node_lock_files_pick_the_manager_and_cover_workspaces(self) -> None:
        with GitRepo() as repo:
            repo.write("web/package.json", '{"workspaces": ["packages/*"]}')
            repo.write("web/pnpm-lock.yaml", "")
            repo.write("web/packages/ui/package.json", "{}")
            repo.write("docs/package.json", '{"packageManager": "yarn@4.5.0"}')
            repo.write("docs/.nvmrc", "22\n")
            repo.write("app/package.json", "{}")
            repo.write("app/bun.lock", "")
            repo.write("app/node_modules/dep/package.json", "{}")
            result = self.run_detect(repo)["node"]
        self.assertEqual(
            [(p["dir"], p["manager"], p["locked"]) for p in result],
            [("app", "bun", True), ("docs", "yarn", False), ("web", "pnpm", True)],
        )
        self.assertEqual(result[1]["version-file"], ".nvmrc")

    def test_multi_module_builds_run_from_their_root(self) -> None:
        with GitRepo() as repo:
            repo.write("pom.xml", "<project/>")
            repo.write("core/pom.xml", "<project/>")
            repo.write("android/settings.gradle.kts", "")
            repo.write("android/app/build.gradle.kts", "")
            repo.write("android/gradlew", "")
            repo.write("native/CMakeLists.txt", "")
            repo.write("native/src/CMakeLists.txt", "")
            repo.write("umbrella/mix.exs", "")
            repo.write("umbrella/apps/web/mix.exs", "")
            result = self.run_detect(repo)
        self.assertEqual(
            [(j["dir"], j["tool"], j["wrapper"]) for j in result["java"]],
            [(".", "maven", False), ("android", "gradle", True)],
        )
        self.assertEqual(result["cmake"], [{"dir": "native"}])
        self.assertEqual([e["dir"] for e in result["elixir"]], ["umbrella"])

    def test_gradle_wins_over_maven_in_the_same_tree(self) -> None:
        with GitRepo() as repo:
            repo.write("build.gradle", "")
            repo.write("legacy/pom.xml", "<project/>")
            result = self.run_detect(repo)["java"]
        self.assertEqual([(j["dir"], j["tool"]) for j in result], [(".", "gradle")])

    def test_dotnet_targets_the_one_solution(self) -> None:
        with GitRepo() as repo:
            repo.write("App.sln", "")
            repo.write("src/App/App.csproj", "<Project/>")
            repo.write("tools/A.csproj", "<Project/>")
            repo.write("tools/B.fsproj", "<Project/>")
            only_root = self.run_detect(repo)["dotnet"]
            repo.write("Other.slnx", "")
            ambiguous = self.run_detect(repo)["dotnet"]
        self.assertEqual(only_root, [{"dir": ".", "target": "App.sln", "global-json": False}])
        self.assertEqual(ambiguous[0]["target"], "")

    def test_ruby_php_swift_and_dart(self) -> None:
        with GitRepo() as repo:
            repo.write("Gemfile", "")
            repo.write(".ruby-version", "3.4\n")
            repo.write("site/Gemfile", "")
            repo.write("api/composer.json", "{}")
            repo.write("Kit/Package.swift", "")
            repo.write("Kit/Tests/KitTests/T.swift", "")
            repo.write("mobile/pubspec.yaml", "name: m\ndependencies:\n  flutter:\n    sdk: flutter\n")
            repo.write("mobile/test/a_test.dart", "")
            repo.write("pkgs/shared/pubspec.yaml", "name: shared\nresolution: workspace\n")
            result = self.run_detect(repo)
        self.assertEqual(
            result["ruby"], [{"dir": ".", "version-file": ".ruby-version"}, {"dir": "site", "version-file": ""}]
        )
        self.assertEqual(result["php"], [{"dir": "api", "version-file": ""}])
        self.assertEqual(result["swift"], [{"dir": "Kit", "tests": True}])
        self.assertEqual(result["dart"], [{"dir": "mobile", "flutter": True, "tests": True}])

    def test_elixir_version_file_needs_erlang_and_elixir(self) -> None:
        with GitRepo() as repo:
            repo.write("mix.exs", "")
            repo.write(".tool-versions", "elixir 1.18.4\n")
            partial = self.run_detect(repo)["elixir"]
            repo.write(".tool-versions", "erlang 28.1\nelixir 1.18.4\n")
            full = self.run_detect(repo)["elixir"]
        self.assertEqual(partial[0]["version-file"], "")
        self.assertEqual(full[0]["version-file"], ".tool-versions")


class HygieneTest(unittest.TestCase):
    def run_hygiene(self, repo: GitRepo, *args: str) -> tuple[int, str]:
        repo.add()
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = hygiene.main(list(args))
        return code, out.getvalue()

    def test_clean_repo_passes(self) -> None:
        with GitRepo() as repo:
            repo.write("a.py", "x = 1\n")
            repo.write("README.md", "line one  \nline two\n")
            code, _ = self.run_hygiene(repo)
        self.assertEqual(code, 0)

    def test_problems_are_reported(self) -> None:
        with GitRepo() as repo:
            repo.write("ws.py", "x = 1 \n")
            repo.write("eof.py", "x = 1")
            repo.write("conflict.txt", "<<<<<<< HEAD\na\n=======\nb\n>>>>>>> branch\n")
            repo.write("mixed.txt", "a\r\nb\n")
            repo.write("bad.json", "{")
            repo.write("bad.toml", "a = ")
            code, out = self.run_hygiene(repo)
        self.assertEqual(code, 1)
        for expected in (
            "file=ws.py,line=1::trailing whitespace",
            "file=eof.py,line=1::no newline at end of file",
            "file=conflict.txt,line=1::merge conflict marker",
            "file=mixed.txt::mixed line endings",
            "file=bad.json::invalid JSON",
            "file=bad.toml::invalid TOML",
        ):
            self.assertIn(expected, out)

    def test_generated_and_excluded_files_are_skipped(self) -> None:
        with GitRepo() as repo:
            repo.write(".gitattributes", "static/** linguist-generated\n")
            repo.write("static/app.js", "minified ")
            repo.write("vendor/lib.js", "minified ")
            code, out = self.run_hygiene(repo, "--exclude", "vendor")
        self.assertEqual(code, 0, out)

    def test_size_limit_spares_lock_files(self) -> None:
        with GitRepo() as repo:
            repo.write("big.txt", "x\n" * 1024)
            repo.write("uv.lock", "x\n" * 1024)
            code, out = self.run_hygiene(repo, "--max-kb", "1")
        self.assertEqual(code, 1)
        self.assertIn("file=big.txt::", out)
        self.assertNotIn("uv.lock", out)

    def test_jsonc_and_binary_files_are_not_parsed(self) -> None:
        with GitRepo() as repo:
            repo.write("tsconfig.json", "{ // comment\n}\n")
            repo.write("image.png", b"\x89PNG\x00\x00 ")
            code, out = self.run_hygiene(repo)
        self.assertEqual(code, 0, out)


class WheelModulesTest(unittest.TestCase):
    def test_top_level_modules(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            wheel = Path(tmp) / "demo-1.0-py3-none-any.whl"
            with zipfile.ZipFile(wheel, "w") as archive:
                for name in (
                    "demo/__init__.py",
                    "demo/core.py",
                    "single.py",
                    "_private.py",
                    "nspkg/sub/mod.py",
                    "fast.cpython-312-x86_64-linux-gnu.so",
                    "demo-1.0.dist-info/METADATA",
                    "demo-1.0.data/scripts/tool",
                ):
                    archive.writestr(name, "")
            self.assertEqual(wheel_modules.modules(str(wheel)), ["demo", "fast", "nspkg", "single"])


class GateTest(unittest.TestCase):
    def needs(self, **results: str) -> dict:
        return {job: {"result": result, "outputs": {}} for job, result in results.items()}

    def test_success_and_skipped_pass(self) -> None:
        passed, _ = gate.decide(self.needs(lint="success", go="skipped"), set(), set())
        self.assertTrue(passed)

    def test_failure_and_cancelled_block(self) -> None:
        for result in ("failure", "cancelled"):
            passed, rows = gate.decide(self.needs(lint="success", e2e=result), set(), set())
            self.assertFalse(passed, result)
            self.assertIn(("e2e", result, "blocks"), rows)

    def test_allowed_failure(self) -> None:
        passed, rows = gate.decide(self.needs(lint="success", nightly="failure"), {"nightly"}, set())
        self.assertTrue(passed)
        self.assertIn(("nightly", "failure", "allowed to fail"), rows)

    def test_must_run_blocks_a_skip(self) -> None:
        passed, _ = gate.decide(self.needs(sekisho="skipped"), set(), {"sekisho"})
        self.assertFalse(passed)

    def test_unknown_names_block(self) -> None:
        # A typo in allowed-failures or must-run would otherwise go unnoticed.
        passed, rows = gate.decide(self.needs(lint="success"), {"lnit"}, set())
        self.assertFalse(passed)
        self.assertEqual(rows[-1][0], "lnit")

    def test_names_accept_commas_spaces_and_newlines(self) -> None:
        self.assertEqual(gate.names("a, b\nc  d,"), {"a", "b", "c", "d"})

    def test_main_writes_the_summary(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            summary = Path(tmp) / "summary.md"
            env = {
                "SEKISHO_NEEDS": '{"lint": {"result": "failure"}}',
                "GITHUB_STEP_SUMMARY": str(summary),
                "SEKISHO_GATE_TITLE": "checks",
            }
            with unittest.mock.patch.dict(os.environ, env), contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(gate.main(), 1)
            self.assertIn("### checks: failed", summary.read_text())

    def test_main_rejects_an_empty_needs(self) -> None:
        with unittest.mock.patch.dict(os.environ, {"SEKISHO_NEEDS": "{}"}), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(gate.main(), 1)


class SarifAnnotateTest(unittest.TestCase):
    def test_findings_become_annotations(self) -> None:
        report = {
            "runs": [
                {
                    "results": [
                        {
                            "ruleId": "rule:a,b",
                            "message": {"text": "50% bad\nsecond line"},
                            "locations": [
                                {
                                    "physicalLocation": {
                                        "artifactLocation": {"uri": "file:///repo/src/a%20b.py"},
                                        "region": {"startLine": 7},
                                    }
                                }
                            ],
                        },
                        {"ruleId": "no-location", "message": {"text": "whole repo"}},
                    ]
                }
            ]
        }
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "r.sarif"
            path.write_text(json.dumps(report))
            out = io.StringIO()
            with unittest.mock.patch.dict(os.environ, {"GITHUB_WORKSPACE": "/repo"}), contextlib.redirect_stdout(out):
                sarif_annotate.main([str(path)])
        lines = out.getvalue().splitlines()
        self.assertEqual(lines[0], "::error file=src/a b.py,line=7,title=rule%3Aa%2Cb::50%25 bad%0Asecond line")
        self.assertEqual(lines[1], "::error title=no-location::whole repo")

    def test_unreadable_report_warns(self) -> None:
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(sarif_annotate.main(["/nonexistent.sarif"]), 0)
        self.assertIn("::warning::", out.getvalue())


if __name__ == "__main__":
    unittest.main()
