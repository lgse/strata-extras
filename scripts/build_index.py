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


def translations(manifest: dict, directory: Path) -> dict[str, dict[str, str]]:
    """The entry's own words for its name and description, by language."""
    found = {}
    for path in sorted((directory / "locales").glob("*.json")):
        table = json.loads(path.read_text())
        texts = {}
        for field, limit in extras.MAX_LISTED_BYTES.items():
            english = manifest.get(field)
            text = table.get(english) if isinstance(english, str) else None
            if extras.plain_text(text, limit):
                texts[field] = text
        if texts:
            found[path.stem] = texts
    return found


def describe(entry: extras.Entry, directory: Path, owners: dict[str, list[str]], filed: dict) -> dict:
    """`filed` is the plugin's table in `listing.toml`; an integration has none."""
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
        item |= {key: filed[key] for key in extras.LISTING_KEYS if key in filed}
    else:
        item |= {
            "category": manifest["category"],
            "protocol": manifest.get("protocol", 1),
            "runtime": manifest["runtime"],
        }
        # Optional: Strata compares the file hashes to find an update.
        if "version" in manifest:
            item["version"] = manifest["version"]
    # Only CODEOWNERS says who maintains a plugin: its manifest changes without a core review.
    listed = extras.entry_owners(owners, entry)
    declared = manifest.get("maintainer") if entry.kind != PLUGINS else None
    maintainer = declared if declared in listed else next(iter(listed), None)
    if maintainer:
        item["maintainer"] = maintainer
    if "min_strata" in manifest:
        item["min_strata"] = manifest["min_strata"]
    locales = directory / "locales"
    if locales.is_dir():
        item["locales"] = sorted(path.stem for path in locales.glob("*.json"))
        item["translations"] = translations(manifest, directory)
    item["files"] = installed_files(directory)
    return item


def build(root: Path, commit: str) -> dict:
    status_file = root / extras.STATUS_FILE
    status = extras.load_status(status_file.read_text()) if status_file.is_file() else {}
    owners_file = root / ".github" / "CODEOWNERS"
    owners = extras.codeowners(owners_file.read_text()) if owners_file.is_file() else {}
    listing_file = root / extras.LISTING_FILE
    listing = extras.load_listing(listing_file.read_text()) if listing_file.is_file() else {}
    listed = []
    for entry, directory in entries(root):
        item = describe(entry, directory, owners, listing.get(entry.id, {}))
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


def encode(index: dict) -> str:
    """Raises ValueError for an index Strata could not read, which would cost every user
    every entry: one holding NaN, which TOML can spell and JSON cannot, or one too long."""
    text = json.dumps(index, indent=2, ensure_ascii=False, allow_nan=False) + "\n"
    if len(text.encode()) > extras.MAX_INDEX_BYTES:
        raise ValueError(f"the index is over the {extras.MAX_INDEX_BYTES // 1024 // 1024} MiB Strata reads")
    return text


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
    arguments.output.write_text(encode(index))
    print(f"wrote {len(index['entries'])} entries to {arguments.output}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
