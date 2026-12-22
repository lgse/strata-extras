# SPDX-License-Identifier: MIT
"""Tests for the repository scripts. Run: python3 -m unittest discover -s scripts/tests"""

from __future__ import annotations

from contextlib import redirect_stderr, redirect_stdout
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import build_index  # noqa: E402
import check_entries  # noqa: E402
import check_versions  # noqa: E402
import extras  # noqa: E402
import plugin_tests  # noqa: E402
import review_gate  # noqa: E402

PLUGIN = """id = "alice.csv-inspector"
name = "CSV Inspector"
version = "1.0.0"
api_version = 1
description = "Previews CSV files."
kinds = ["preview"]
"""

INTEGRATION = """schema_version = 1
id = "example"
name = "Example"
description = "Sends files to Example."
category = "other"
maintainer = "bob"
runtime = "python3"
entry = "provider.py"
"""

LISTING = """["alice.csv-inspector"]
category = "documents"
topics = ["csv", "tables"]
"""

CODEOWNERS = """* @core
/plugins/alice.csv-inspector/ @alice @core
/integrations/example/ @bob @core
"""


def write(root: Path, files: dict[str, str]) -> None:
    for relative, text in files.items():
        path = root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)


def repository(root: Path) -> dict[str, str]:
    return {
        ".github/CODEOWNERS": CODEOWNERS,
        ".github/core-maintainers": "core\n",
        "listing.toml": LISTING,
        "plugins/alice.csv-inspector/manifest.toml": PLUGIN,
        "plugins/alice.csv-inspector/init.luau": "return {}\n",
        "plugins/alice.csv-inspector/README.md": "# CSV Inspector\n",
        "integrations/example/catalog.toml": INTEGRATION,
        "integrations/example/provider.py": "print()\n",
        "integrations/example/README.md": "# Example\n",
    }


class GrantsTest(unittest.TestCase):
    def test_lists_what_consent_records(self):
        manifest = extras.parse_toml(
            """capabilities = ["Process", "UnixHttp", "clipboard"]
[process]
scope = "ancestor_root"
allowed_programs = ["git"]
[annotations]
ancestor_markers = [".git"]
[unix_http]
allowed_sockets = ["/run/x.sock"]
allowed_paths = ["/status"]
"""
        )
        self.assertEqual(
            extras.grants(manifest),
            {
                "run",
                "process",
                "unix_http",
                "clipboard",
                "process:git",
                "process-scope:ancestor_root",
                "process-root:.git",
                "unix-socket:/run/x.sock",
                "unix-path:/status",
            },
        )

    def test_active_file_scope_records_no_scope(self):
        manifest = {"capabilities": ["process"], "process": {"allowed_programs": ["magick"]}}
        self.assertEqual(extras.grants(manifest), {"run", "process", "process:magick"})


class CheckEntriesTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.root = Path(self.directory.name)
        write(self.root, repository(self.root))

    def tearDown(self):
        self.directory.cleanup()

    def test_valid_repository_passes(self):
        self.assertEqual(check_entries.check(self.root, set()), [])

    def test_rejects_bundled_ids_and_reserved_namespace(self):
        write(self.root, {"plugins/strata.thing/manifest.toml": PLUGIN.replace("alice.csv-inspector", "strata.thing")})
        problems = check_entries.check(self.root, {"example"})
        self.assertTrue(any("strata.thing: the strata. namespace" in p for p in problems))
        self.assertTrue(any("integrations/example: Strata bundles" in p for p in problems))

    def test_an_entry_that_moved_here_may_still_be_bundled(self):
        moved = {"integrations/localsend/catalog.toml": INTEGRATION.replace('"example"', '"localsend"')}
        write(self.root, moved)
        problems = check_entries.check(self.root, {"localsend"})
        self.assertFalse(any("Strata bundles" in p for p in problems), problems)

    def test_a_plugin_that_moved_here_keeps_its_strata_id(self):
        moved = "strata.tailscale-sftp"
        write(self.root, {f"plugins/{moved}/manifest.toml": PLUGIN.replace("alice.csv-inspector", moved)})
        problems = check_entries.check(self.root, {moved})
        self.assertFalse(any("namespace" in p or "Strata bundles" in p for p in problems), problems)

    def test_rejects_mismatched_id_and_shipped_registration(self):
        write(
            self.root,
            {
                "integrations/example/catalog.toml": INTEGRATION.replace('id = "example"', 'id = "other"'),
                "integrations/example/provider.json": "{}",
            },
        )
        problems = check_entries.check(self.root, set())
        self.assertIn("integrations/example: catalog id 'other' must match the directory name", problems)
        self.assertIn("integrations/example: provider.json: Strata writes this file on install; do not ship it", problems)

    def test_rejects_unlisted_maintainer_and_stray_plugin_files(self):
        write(
            self.root,
            {
                "integrations/example/catalog.toml": INTEGRATION.replace('"bob"', '"carol"'),
                "plugins/alice.csv-inspector/run.sh": "#!/bin/sh\n",
                "plugins/alice.csv-inspector/locales/de.json": json.dumps({"CSV Inspector": "CSV-Prüfer"}),
            },
        )
        problems = check_entries.check(self.root, set())
        self.assertTrue(any("maintainer 'carol' must be listed" in p for p in problems))
        self.assertTrue(any("run.sh: plugins hold only" in p for p in problems))
        self.assertFalse(any("locales/de.json" in p for p in problems))


    def test_rejects_files_strata_would_not_install(self):
        table = json.dumps({"CSV Inspector": "x" * extras.MAX_LOCALE_BYTES})
        many = {f"integrations/example/{n}.py": "" for n in range(extras.MAX_INTEGRATION_FILES)}
        write(
            self.root,
            many
            | {
                "plugins/alice.csv-inspector/src/a b.luau": "return 1\n",
                "plugins/alice.csv-inspector/big.luau": "-" * (extras.MAX_FILE_BYTES + 1),
                "plugins/alice.csv-inspector/locales/de.json": table,
                "integrations/example/lib/helper.py": "",
                "integrations/example/_helpers.py": "",
                "integrations/example/tests/_fixture.py": "",
                "integrations/example/catalog.toml": INTEGRATION + 'version = "1.0"\nprotocol = nan\nmin_strata = 1.5\n',
            },
        )
        problems = check_entries.check(self.root, set())
        for expected in (
            "alice.csv-inspector: src/a b.luau: use at most 200",
            "alice.csv-inspector: big.luau: must be at most 1024 KiB",
            "alice.csv-inspector: locales/de.json: must be at most 64 KiB",
            "example: lib/helper.py: Strata installs no directory but locales/",
            "example: must have at most 32 files",
            "example: _helpers.py: a name starting with . or _ is not installed",
            "example: catalog version must be MAJOR.MINOR.PATCH",
            "example: catalog min_strata must be MAJOR.MINOR.PATCH",
            "example: catalog protocol must be an integer",
        ):
            self.assertTrue(any(expected in p for p in problems), (expected, problems))

    def test_a_final_newline_passes_no_name_or_version_rule(self):
        write(
            self.root,
            {
                "plugins/alice.csv-inspector/locales/de.json\n": "{}",
                "integrations/example/helper\n": "",
                "integrations/example/catalog.toml": INTEGRATION + 'version = "1.0.0\\n"\n',
            },
        )
        problems = check_entries.check(self.root, set())
        for expected in (
            "alice.csv-inspector: locales/de.json\n: expected <language>.json",
            "example: helper\n: use at most 200",
            "example: catalog version must be MAJOR.MINOR.PATCH",
        ):
            self.assertTrue(any(expected in p for p in problems), (expected, problems))

    def test_rejects_an_entry_script_strata_would_not_install(self):
        write(
            self.root,
            {
                "plugins/alice.csv-inspector/manifest.toml": PLUGIN + 'entry = "tests/main.luau"\n',
                "plugins/alice.csv-inspector/tests/main.luau": "return {}\n",
                "integrations/example/catalog.toml": INTEGRATION.replace('"provider.py"', '"./provider.py"'),
            },
        )
        self.assertEqual(
            check_entries.check(self.root, set()),
            [
                "plugins/alice.csv-inspector: entry script 'tests/main.luau' is not among the files Strata installs",
                "integrations/example: entry './provider.py' is not among the files Strata installs",
            ],
        )

    def test_rejects_text_strata_would_not_show(self):
        write(
            self.root,
            {
                "plugins/alice.csv-inspector/manifest.toml": PLUGIN.replace("Previews CSV files.", "Previews\\nCSV files."),
                "plugins/alice.csv-inspector/locales/fr.json": '{"Rows": "\\ud83d"}',
                "integrations/example/catalog.toml": INTEGRATION.replace("Sends files to Example.", "x" * 401),
                "integrations/example/locales/de.json": json.dumps({"Example": " ", "x" * 401: "y" * 1601}),
            },
        )
        problems = check_entries.check(self.root, set())
        for expected in (
            "alice.csv-inspector: manifest description must be one line of plain text, at most 1600 bytes",
            "alice.csv-inspector: locales/fr.json: has text that is not valid Unicode",
            "example: catalog description must be one line of plain text, at most 400 bytes",
            "example: locales/de.json: the name must be one line of plain text, at most 256 bytes",
            "example: locales/de.json: the description must be one line of plain text, at most 1600 bytes",
        ):
            self.assertTrue(any(expected in p for p in problems), (expected, problems))
        self.assertEqual(len(problems), 5, problems)


class StatusTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.root = Path(self.directory.name)
        write(self.root, repository(self.root))

    def tearDown(self):
        self.directory.cleanup()

    def test_index_carries_status_and_removed_entries(self):
        write(self.root, {"status.toml": '"alice.csv-inspector" = "unmaintained"\ngone = "removed"\n"bob.old" = "removed"\n'})
        self.assertEqual(check_entries.check(self.root, set()), [])
        index = build_index.build(self.root, "0" * 40)
        status = {entry["id"]: entry["status"] for entry in index["entries"]}
        self.assertEqual(status, {"alice.csv-inspector": "unmaintained", "example": "active"})
        self.assertEqual(
            index["removed"],
            [{"kind": "plugin", "id": "bob.old"}, {"kind": "integration", "id": "gone"}],
        )

    def test_rejects_inconsistent_status(self):
        write(self.root, {"status.toml": 'example = "removed"\nnobody = "unmaintained"\n'})
        problems = check_entries.check(self.root, set())
        self.assertIn("status.toml: example is marked removed; delete its directory too", problems)
        self.assertIn("status.toml: nobody is marked unmaintained but does not exist", problems)

    def test_rejects_unknown_status(self):
        write(self.root, {"status.toml": 'example = "deprecated"\n'})
        (problem,) = check_entries.check(self.root, set())
        self.assertIn("status must be one of removed, unmaintained", problem)


class ListingTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.root = Path(self.directory.name)
        write(self.root, repository(self.root))

    def tearDown(self):
        self.directory.cleanup()

    def problems(self, listing: str) -> list[str]:
        write(self.root, {"listing.toml": listing})
        return check_entries.check(self.root, set())

    def test_index_files_a_plugin_under_its_category_and_topics(self):
        index = build_index.build(self.root, "0" * 40)
        by_id = {entry["id"]: entry for entry in index["entries"]}
        plugin = by_id["alice.csv-inspector"]
        self.assertEqual((plugin["category"], plugin["topics"]), ("documents", ["csv", "tables"]))
        self.assertEqual(by_id["example"]["category"], "other", "an integration keeps its catalog's category")
        self.assertNotIn("topics", by_id["example"])

    def test_topics_are_optional(self):
        self.assertEqual(self.problems('["alice.csv-inspector"]\ncategory = "other"\n'), [])
        (plugin,) = (e for e in build_index.build(self.root, "0" * 40)["entries"] if e["kind"] == "plugin")
        self.assertEqual(plugin["category"], "other")
        self.assertNotIn("topics", plugin)

    def test_every_plugin_and_nothing_else_has_a_table(self):
        problems = self.problems('example = { category = "other" }\n"bob.gone" = { category = "media" }\n')
        self.assertEqual(
            problems,
            [
                "listing.toml: alice.csv-inspector has no table; add one with its category",
                "listing.toml: bob.gone is not a plugin here; delete its table",
                "listing.toml: example is not a plugin here; delete its table",
            ],
        )
        (self.root / "listing.toml").unlink()
        self.assertEqual(len(check_entries.check(self.root, set())), 1)

    def test_rejects_what_strata_would_not_show(self):
        cases = {
            'topics = ["csv"]': "category must be one of developer, network",
            'category = "games"': "category must be one of developer, network",
            'category = "media"\nkind = "preview"': "has only category and topics, not kind",
            'category = "media"\ntopics = "csv"': "topics must be a list of at most 5",
            'category = "media"\ntopics = ["a", "b", "c", "d", "e", "f"]': "topics must be a list of at most 5",
            'category = "media"\ntopics = ["csv", "csv"]': "topics must not repeat",
        }
        refused = ["", "CSV", "-csv", "csv-", "c sv", "tablé", "csv\\n", "x" * 25]
        for topic in refused:
            cases[f'category = "media"\ntopics = ["{topic}"]'] = "must be 1 to 24 lowercase letters"
        cases['category = "media"\ntopics = [5]'] = "must be 1 to 24 lowercase letters"
        for table, expected in cases.items():
            (problem,) = self.problems(f'["alice.csv-inspector"]\n{table}\n')
            self.assertTrue(problem.startswith("listing.toml: alice.csv-inspector: "), problem)
            self.assertIn(expected, problem, table)
        accepted = ", ".join(f'"{topic}"' for topic in ("a", "7z", "csv-files", "x" * 24))
        self.assertEqual(self.problems(f'["alice.csv-inspector"]\ncategory = "media"\ntopics = [{accepted}]\n'), [])

    def test_rejects_a_listing_that_is_not_tables(self):
        (problem,) = self.problems('"alice.csv-inspector" = "documents"\n')
        self.assertEqual(problem, "listing.toml: alice.csv-inspector: must be a table with a category")
        (problem,) = self.problems("[broken\n")
        self.assertTrue(problem.startswith("listing.toml: "), problem)

    def test_a_manifest_names_neither(self):
        manifest = PLUGIN + 'category = "documents"\ntopics = ["csv"]\n'
        write(self.root, {"plugins/alice.csv-inspector/manifest.toml": manifest})
        problems = check_entries.check(self.root, set())
        self.assertEqual(len(problems), 2, problems)
        for key in ("category", "topics"):
            self.assertTrue(any(f"manifest {key} belongs in listing.toml" in p for p in problems), problems)


class BuildIndexTest(unittest.TestCase):
    def test_hashes_only_installed_files(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            write(root, repository(root) | {"integrations/example/tests/test_provider.py": ""})
            index = build_index.build(root, "0" * 40)
        by_id = {entry["id"]: entry for entry in index["entries"]}
        self.assertEqual(set(by_id["example"]["files"]), {"catalog.toml", "provider.py"})
        self.assertEqual(by_id["example"]["protocol"], 1)
        self.assertEqual(by_id["alice.csv-inspector"]["grants"], ["run"])
        self.assertEqual(set(by_id["alice.csv-inspector"]["files"]), {"manifest.toml", "init.luau"})


    def test_lists_translations_maintainers_and_versions(self):
        german = {"CSV Inspector": "CSV-Prüfer", "Previews CSV files.": " ", "Rows": "Zeilen"}
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            write(
                root,
                repository(root)
                | {
                    "plugins/alice.csv-inspector/locales/de.json": json.dumps(german),
                    "plugins/alice.csv-inspector/locales/fr.json": json.dumps({"CSV Inspector": "Inspecteur\u202fCSV"}),
                    "plugins/alice.csv-inspector/manifest.toml": PLUGIN + 'maintainer = "mallory"\n',
                    "integrations/example/catalog.toml": INTEGRATION + 'version = "1.2.0"\n',
                },
            )
            index = build_index.build(root, "0" * 40)
        by_id = {entry["id"]: entry for entry in index["entries"]}
        plugin, integration = by_id["alice.csv-inspector"], by_id["example"]
        self.assertEqual(plugin["translations"], {"de": {"name": "CSV-Prüfer"}, "fr": {"name": "Inspecteur\u202fCSV"}})
        self.assertEqual((plugin["maintainer"], integration["maintainer"]), ("alice", "bob"))
        self.assertEqual(integration["version"], "1.2.0")

    def test_writes_no_index_strata_cannot_read(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            write(root, repository(root))
            index = build_index.build(root, "0" * 40)
            self.assertEqual(json.loads(build_index.encode(index)), index)
            with mock.patch.object(extras, "MAX_INDEX_BYTES", 100), self.assertRaisesRegex(ValueError, "MiB"):
                build_index.encode(index)
            write(root, {"plugins/alice.csv-inspector/manifest.toml": PLUGIN + "min_strata = nan\n"})
            with self.assertRaisesRegex(ValueError, "nan"):
                build_index.encode(build_index.build(root, "0" * 40))


class ReviewGateTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.root = Path(self.directory.name)
        self.previous = Path.cwd()
        subprocess.run(["git", "init", "-q", "-b", "main", str(self.root)], check=True)
        os.chdir(self.root)
        write(self.root, repository(self.root))
        self.base = self.commit("base")

    def tearDown(self):
        os.chdir(self.previous)
        self.directory.cleanup()

    def commit(self, message: str) -> str:
        subprocess.run(["git", "add", "-A"], check=True)
        subprocess.run(
            ["git", "-c", "user.name=t", "-c", "user.email=t@example.invalid", "commit", "-q", "-m", message],
            check=True,
        )
        return subprocess.run(["git", "rev-parse", "HEAD"], check=True, capture_output=True, text=True).stdout.strip()

    def change(self, files: dict[str, str]) -> str:
        write(self.root, files)
        return self.commit("change")

    def reasons(self, head: str, author: str) -> list[str]:
        return review_gate.reasons_for(self.base, head, author)

    def test_maintainer_update_without_new_permissions_needs_no_review(self):
        head = self.change({"plugins/alice.csv-inspector/init.luau": "return { x = 1 }\n"})
        self.assertEqual(self.reasons(head, "alice"), [])

    def test_other_author_needs_review(self):
        head = self.change({"plugins/alice.csv-inspector/init.luau": "return { x = 1 }\n"})
        self.assertEqual(len(self.reasons(head, "mallory")), 1)

    def test_new_permissions_need_review(self):
        manifest = PLUGIN + 'capabilities = ["process"]\n[process]\nallowed_programs = ["curl"]\n'
        head = self.change({"plugins/alice.csv-inspector/manifest.toml": manifest})
        (reason,) = self.reasons(head, "alice")
        self.assertIn("process:curl", reason)

    def test_fewer_permissions_need_no_review(self):
        manifest = PLUGIN + 'capabilities = ["clipboard"]\n'
        write(self.root, {"plugins/alice.csv-inspector/manifest.toml": manifest})
        self.base = self.commit("with clipboard")
        head = self.change({"plugins/alice.csv-inspector/manifest.toml": PLUGIN})
        self.assertEqual(self.reasons(head, "alice"), [])

    def test_integrations_new_plugins_and_repository_files_need_review(self):
        head = self.change(
            {
                "integrations/example/provider.py": "print(1)\n",
                "plugins/alice.other/manifest.toml": PLUGIN.replace("csv-inspector", "other"),
                ".github/CODEOWNERS": CODEOWNERS + "/plugins/alice.other/ @alice\n",
            }
        )
        reasons = self.reasons(head, "alice")
        self.assertEqual(len(reasons), 3, reasons)

    def test_codeowners_comes_from_the_base(self):
        head = self.change(
            {
                ".github/CODEOWNERS": CODEOWNERS.replace("@alice", "@mallory"),
                "plugins/alice.csv-inspector/init.luau": "return {}\n-- x\n",
            }
        )
        reasons = self.reasons(head, "mallory")
        self.assertTrue(any("@mallory is not its maintainer" in reason for reason in reasons))

    def test_main_requires_a_core_approver(self):
        head = self.change({"integrations/example/provider.py": "print(1)\n"})
        args = ["--base", self.base, "--head", head, "--author", "bob"]
        with open("/dev/null", "w") as quiet:
            stdout, sys.stdout = sys.stdout, quiet
            try:
                self.assertEqual(review_gate.main(args), 1)
                self.assertEqual(review_gate.main([*args, "--approved-by", "bob"]), 1)
                self.assertEqual(review_gate.main([*args, "--approved-by", "core"]), 0)
            finally:
                sys.stdout = stdout


class CheckVersionsTest(ReviewGateTest):
    def problems(self, head: str) -> list[str]:
        return check_versions.problems(self.base, head)

    def test_changed_files_need_a_higher_version(self):
        head = self.change({"plugins/alice.csv-inspector/init.luau": "return { x = 1 }\n"})
        (problem,) = self.problems(head)
        self.assertIn("raise version above 1.0.0", problem)

    def test_bumped_version_passes(self):
        head = self.change(
            {
                "plugins/alice.csv-inspector/init.luau": "return { x = 1 }\n",
                "plugins/alice.csv-inspector/manifest.toml": PLUGIN.replace("1.0.0", "1.0.1"),
            }
        )
        self.assertEqual(self.problems(head), [])

    def test_readme_and_tests_need_no_bump_but_translations_do(self):
        head = self.change(
            {
                "plugins/alice.csv-inspector/README.md": "# CSV Inspector, documented\n",
                "plugins/alice.csv-inspector/tests/test.luau": "return {}\n",
            }
        )
        self.assertEqual(self.problems(head), [])
        head = self.change({"plugins/alice.csv-inspector/locales/de.json": "{}"})
        self.assertEqual(len(self.problems(head)), 1)

    def test_a_versioned_integration_needs_a_bump_and_keeps_its_version(self):
        catalog = "integrations/example/catalog.toml"
        base = self.change({catalog: INTEGRATION + 'version = "1.0.0"\n'})
        self.assertEqual(self.problems(base), [], "adding a version")
        changed = {"integrations/example/provider.py": "print(1)\n"}
        (problem,) = check_versions.problems(base, self.change(changed))
        self.assertIn("raise version above 1.0.0", problem)
        (problem,) = check_versions.problems(base, self.change({catalog: INTEGRATION}))
        self.assertIn("keep the version, which was 1.0.0", problem)

    def test_semver_precedence(self):
        ordered = ["1.0.0-alpha", "1.0.0-alpha.1", "1.0.0-beta", "1.0.0-beta.2", "1.0.0-beta.11", "1.0.0-rc.1", "1.0.0", "1.0.1", "1.10.0"]
        keys = [check_versions.parse(version) for version in ordered]
        self.assertEqual(keys, sorted(keys))
        for refused in ("1.0.0\n", "1.0.0-rc..1", "1.0.0-01", "1.0.0-"):
            self.assertIsNone(check_versions.parse(refused), refused)
        self.assertIsNone(check_versions.parse("1.0"))
        self.assertIsNone(check_versions.parse("01.0.0"))


# Stands in for `luau`: a test passes when the entry script has the name the tests
# require and the test itself does not say "fail".
INTERPRETER = """#!/bin/sh
[ -f "$(dirname "$1")/../entry.luau" ] && ! grep -q fail "$1"
"""


class PluginTestsTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.root = Path(self.directory.name)
        self.plugin = "plugins/alice.csv-inspector"
        files = {
            "luau": INTERPRETER,
            f"{self.plugin}/manifest.toml": PLUGIN,
            f"{self.plugin}/init.luau": "return {}\n",
            f"{self.plugin}/tests/test_first.luau": "",
        }
        write(self.root, files)
        (self.root / "luau").chmod(0o755)

    def tearDown(self):
        self.directory.cleanup()

    def run_tests(self) -> int:
        arguments = ["--root", str(self.root / "plugins"), "--luau", str(self.root / "luau")]
        with open(os.devnull, "w") as quiet, redirect_stdout(quiet), redirect_stderr(quiet):
            return plugin_tests.main(arguments)

    def test_passes_when_every_test_passes(self):
        self.assertEqual(self.run_tests(), 0)

    def test_one_failing_test_fails_the_run(self):
        tests = f"{self.plugin}/tests"
        write(self.root, {f"{tests}/test_another.luau": "fail", f"{tests}/test_last.luau": ""})
        self.assertEqual(self.run_tests(), 1)

    def test_refuses_an_entry_script_outside_the_plugin(self):
        outside = self.root / "outside.luau"
        outside.write_text("return {}\n")
        for entry in (str(outside), "../../outside.luau"):
            write(self.root, {f"{self.plugin}/manifest.toml": PLUGIN + f'entry = "{entry}"\n'})
            self.assertEqual(self.run_tests(), 1, entry)
            self.assertTrue(outside.is_file(), entry)


if __name__ == "__main__":
    unittest.main()
