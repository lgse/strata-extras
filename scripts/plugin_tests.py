#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Run the tests of every plugin under plugins/.

Each plugins/<id>/tests/test_*.luau runs with Luau's own `luau`, which knows
nothing of Strata: a test gives the plugin stand-ins for the parts of the API it
uses, by setting them in `getfenv(<a function of the plugin>)`. A test fails by
raising an error.

`luau` resolves a file named `init` differently from Strata, so the tests run in
a copy of the plugin whose entry script is named `entry.luau`.
"""

from __future__ import annotations

import argparse
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import tomllib

ENTRY = "entry.luau"
TIMEOUT_SECONDS = 60


def test_files(plugin: Path) -> list[Path]:
    return sorted((plugin / "tests").glob("test_*.luau"))


def run_plugin(plugin: Path, luau: str) -> bool:
    manifest = tomllib.loads((plugin / "manifest.toml").read_text())
    entry = manifest.get("entry", "init.luau")
    if entry != ENTRY and (plugin / ENTRY).exists():
        print(f"{plugin.name}: the tests need the name {ENTRY} for the entry script", file=sys.stderr)
        return False
    passed = True
    with tempfile.TemporaryDirectory() as temporary:
        copy = Path(temporary) / "plugin"
        shutil.copytree(plugin, copy, symlinks=True)
        (copy / entry).rename(copy / ENTRY)
        for test in test_files(plugin):
            print(f"== {plugin.name}: {test.name}", flush=True)
            try:
                result = subprocess.run(
                    [luau, str(copy / "tests" / test.name)], check=False, timeout=TIMEOUT_SECONDS
                )
            except subprocess.TimeoutExpired:
                print(f"{test.name}: still running after {TIMEOUT_SECONDS} seconds", file=sys.stderr)
                passed = False
                continue
            passed = passed and result.returncode == 0
    return passed


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parent.parent / "plugins")
    parser.add_argument("--luau", default="luau", help="the luau program, by default the one on PATH")
    arguments = parser.parse_args(argv)
    if shutil.which(arguments.luau) is None:
        print(f"{arguments.luau} was not found", file=sys.stderr)
        return 2
    plugins = [path.parent for path in sorted(arguments.root.glob("*/manifest.toml"))]
    failures = [plugin.name for plugin in plugins if test_files(plugin) and not run_plugin(plugin, arguments.luau)]
    if failures:
        print(f"failed: {', '.join(failures)}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
