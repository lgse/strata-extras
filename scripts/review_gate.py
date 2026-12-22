#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Decide whether a pull request needs a core maintainer's approval.

A plugin's maintainer may update their own plugin without a core review, as
long as the update asks for nothing new: no capability, program, mount scope,
socket or request path the previous version lacked. Everything else needs a
core maintainer to add the `core-approved` label after the last push:

- a new or removed entry;
- any change to an integration, since integrations run unsandboxed;
- a plugin change by someone other than its maintainer;
- a plugin change that asks for new permissions or whose manifest no longer parses;
- any file outside plugins/ and integrations/.

The pull request is read only as data: CODEOWNERS and the list of core
maintainers come from the base commit, and nothing from the head is run.
"""

from __future__ import annotations

import argparse
import os
import subprocess
import sys

import extras
from extras import PLUGINS, Entry


def git(*args: str) -> str:
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout


def show(commit: str, path: str) -> str | None:
    result = subprocess.run(["git", "show", f"{commit}:{path}"], capture_output=True, text=True)
    return result.stdout if result.returncode == 0 else None


def changed_paths(base: str, head: str) -> list[str]:
    merge_base = git("merge-base", base, head).strip()
    output = git("diff", "--name-only", "--no-renames", "-z", merge_base, head)
    return [path for path in output.split("\0") if path]


def plugin_reasons(entry: Entry, base: str, head: str, author: str, owners: dict[str, list[str]]) -> list[str]:
    before = show(base, f"{entry.path}/manifest.toml")
    after = show(head, f"{entry.path}/manifest.toml")
    if before is None and after is None:
        return [f"{entry.path} has no manifest.toml"]
    if before is None:
        return [f"{entry.path} is a new plugin"]
    if after is None:
        return [f"{entry.path} is removed"]
    reasons = []
    maintainers = set(extras.entry_owners(owners, entry))
    if author not in maintainers:
        reasons.append(f"{entry.path}: @{author} is not its maintainer in CODEOWNERS")
    try:
        added = extras.grants(extras.parse_toml(after)) - extras.grants(extras.parse_toml(before))
    except ValueError as error:
        return [*reasons, f"{entry.path}: manifest.toml does not parse ({error})"]
    if added:
        reasons.append(f"{entry.path} asks for new permissions: {', '.join(sorted(added))}")
    return reasons


def reasons_for(base: str, head: str, author: str) -> list[str]:
    owners = extras.codeowners(show(base, ".github/CODEOWNERS") or "")
    reasons = []
    touched: list[Entry] = []
    for path in changed_paths(base, head):
        entry = extras.entry_of(path)
        if entry is None:
            reasons.append(f"{path} is outside plugins/ and integrations/")
        elif entry not in touched:
            touched.append(entry)
    for entry in touched:
        if entry.kind == PLUGINS:
            reasons += plugin_reasons(entry, base, head, author, owners)
        else:
            reasons.append(f"{entry.path} is an integration, which runs unsandboxed")
    return reasons


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--base", required=True, help="the base branch commit")
    parser.add_argument("--head", required=True, help="the pull request's head commit")
    parser.add_argument("--author", required=True, help="the pull request author's login")
    parser.add_argument(
        "--approved-by",
        default="",
        help="who added the core-approved label after the last push, if anyone",
    )
    arguments = parser.parse_args(argv)
    core = extras.core_maintainers(show(arguments.base, ".github/core-maintainers") or "")
    reasons = reasons_for(arguments.base, arguments.head, arguments.author)
    approver = arguments.approved_by.lstrip("@")

    lines = []
    if not reasons:
        lines.append("No core review needed: the maintainer's own plugin update asks for nothing new.")
        passed = True
    elif approver and approver in core:
        lines.append(f"Core review needed and given by @{approver}:")
        passed = True
    else:
        if approver:
            lines.append(f"@{approver} added core-approved but is not listed in .github/core-maintainers.")
        lines.append("A core maintainer must review this and add the `core-approved` label:")
        passed = False
    lines += [f"- {reason}" for reason in reasons]
    report = "\n".join(lines)
    print(report)
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as handle:
            handle.write(report + "\n")
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
