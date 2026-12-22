#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Require a higher version for every entry whose installed files change.

Strata compares the version in the index with the installed one to offer an
update, so a change that keeps the old version would never reach users.
An integration may leave its version out: Strata compares its file hashes, and
the version only tells users what they get.
"""

from __future__ import annotations

import argparse
import re
import subprocess
import sys

import extras
from extras import INTEGRATIONS

IDENTIFIER = r"(?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*)"
VERSION = re.compile(rf"^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-({IDENTIFIER}(?:\.{IDENTIFIER})*))?\Z")


def parse(version: str) -> tuple | None:
    """A sortable key for MAJOR.MINOR.PATCH[-PRERELEASE], following SemVer precedence."""
    match = VERSION.match(version)
    if not match:
        return None
    major, minor, patch, prerelease = match.groups()
    if prerelease is None:
        # A release sorts after every prerelease of the same version.
        tail: tuple = (1,)
    else:
        tail = (0, *((0, int(part), "") if part.isdigit() else (1, 0, part) for part in prerelease.split(".")))
    return (int(major), int(minor), int(patch), tail)


def git(*args: str) -> str:
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout


def show(commit: str, path: str) -> str | None:
    result = subprocess.run(["git", "show", f"{commit}:{path}"], capture_output=True, text=True)
    return result.stdout if result.returncode == 0 else None


def version_of(text: str | None) -> str | None:
    if text is None:
        return None
    try:
        value = extras.parse_toml(text).get("version")
    except ValueError:
        return None
    return value if isinstance(value, str) else None


def problems(base: str, head: str) -> list[str]:
    merge_base = git("merge-base", base, head).strip()
    changed: dict[extras.Entry, bool] = {}
    output = git("diff", "--name-only", "--no-renames", "-z", merge_base, head)
    for path in filter(None, output.split("\0")):
        entry = extras.entry_of(path)
        if entry is None:
            continue
        relative = path.split("/", 2)[2]
        changed[entry] = changed.get(entry, False) or extras.installed(relative)
    found = []
    for entry, installed_files_changed in changed.items():
        manifest = show(head, f"{entry.path}/{entry.manifest}")
        if manifest is None:
            continue  # removed
        after = version_of(manifest)
        before = version_of(show(merge_base, f"{entry.path}/{entry.manifest}"))
        if entry.kind == INTEGRATIONS and after is None:
            if before is not None:
                found.append(f"{entry.path}: keep the version, which was {before}")
            continue
        if after is None or parse(after) is None:
            found.append(f"{entry.path}: version must be MAJOR.MINOR.PATCH, optionally with a -prerelease")
            continue
        if before is None or not installed_files_changed:
            continue  # a new entry, or only its README or tests changed
        old = parse(before)
        if old is not None and parse(after) <= old:
            found.append(f"{entry.path}: files changed, so raise version above {before} (now {after})")
    return found


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--base", required=True, help="the branch the change merges into, such as origin/main")
    parser.add_argument("--head", default="HEAD")
    arguments = parser.parse_args(argv)
    found = problems(arguments.base, arguments.head)
    for problem in found:
        print(problem)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
