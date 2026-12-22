#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Write index.json, the list of entries Strata offers to install.

Strata fetches the index from a release, downloads an entry's files at the
recorded commit and installs them only if every hash matches
(lgse/strata#3568).
"""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import sys

import extras
from check_entries import entries
from extras import PLUGINS

INDEX_SCHEMA_VERSION = 1


def installed_files(directory: Path) -> dict[str, str]:
    hashes = {}
    for path in sorted(directory.rglob("*")):
        relative = path.relative_to(directory).as_posix()
        if path.is_file() and extras.installed(relative):
            hashes[relative] = hashlib.sha256(path.read_bytes()).hexdigest()
    return hashes


def describe(entry: extras.Entry, directory: Path) -> dict:
    manifest = extras.parse_toml((directory / entry.manifest).read_text())
    item = {
        "kind": "plugin" if entry.kind == PLUGINS else "integration",
        "id": entry.id,
        "name": manifest["name"],
        "description": manifest.get("description", ""),
        "path": entry.path,
    }
    if entry.kind == PLUGINS:
        item |= {
            "version": manifest["version"],
            "api_version": manifest["api_version"],
            "kinds": manifest["kinds"],
            "grants": sorted(extras.grants(manifest)),
        }
    else:
        # Integrations have no version field; the file hashes identify a release.
        item |= {
            "category": manifest["category"],
            "protocol": manifest.get("protocol", 1),
            "runtime": manifest["runtime"],
        }
    if "min_strata" in manifest:
        item["min_strata"] = manifest["min_strata"]
    locales = directory / "locales"
    if locales.is_dir():
        item["locales"] = sorted(path.stem for path in locales.glob("*.json"))
    item["files"] = installed_files(directory)
    return item


def build(root: Path, commit: str) -> dict:
    status_file = root / extras.STATUS_FILE
    status = extras.load_status(status_file.read_text()) if status_file.is_file() else {}
    listed = []
    for entry, directory in entries(root):
        item = describe(entry, directory)
        item["status"] = status.get(entry.id, "active")
        listed.append(item)
    removed = [
        {"kind": "plugin" if extras.kind_of(entry_id) == PLUGINS else "integration", "id": entry_id}
        for entry_id, value in sorted(status.items())
        if value == "removed"
    ]
    return {
        "schema_version": INDEX_SCHEMA_VERSION,
        "repository": "lgse/strata-extras",
        "commit": commit,
        "entries": listed,
        "removed": removed,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parent.parent)
    parser.add_argument("--commit", required=True, help="the full commit SHA the files are fetched at")
    parser.add_argument("--output", type=Path, default=Path("index.json"))
    arguments = parser.parse_args(argv)
    if len(arguments.commit) != 40:
        print("--commit must be a full 40-character SHA", file=sys.stderr)
        return 2
    index = build(arguments.root, arguments.commit)
    arguments.output.write_text(json.dumps(index, indent=2, ensure_ascii=False) + "\n")
    print(f"wrote {len(index['entries'])} entries to {arguments.output}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
