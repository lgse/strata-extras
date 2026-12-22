#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Check every plugin and integration against this repository's rules.

Pass --strata with a checkout of lgse/strata to also reject ids that Strata
bundles. Exits non-zero and prints one problem per line when anything fails.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import struct
import sys

import extras
from check_versions import parse as parse_version
from extras import INTEGRATIONS, PLUGINS, Entry

PLUGIN_FILE_SUFFIXES = {".luau"}
PLUGIN_TOP_LEVEL_FILES = {"manifest.toml", "README.md", "LICENSE"}
MAX_ICON_BYTES = 64 * 1024
MAX_ICON_SIDE = 256


def bundled_ids(strata: Path) -> set[str]:
    ids = set()
    plugins = strata / "data" / "plugins"
    if plugins.is_dir():
        ids |= {path.name for path in plugins.iterdir() if (path / "manifest.toml").is_file()}
    integrations = strata / "integrations"
    if integrations.is_dir():
        ids |= {path.name for path in integrations.iterdir() if (path / "catalog.toml").is_file()}
    return ids


def entries(root: Path) -> list[tuple[Entry, Path]]:
    found = []
    for kind in (PLUGINS, INTEGRATIONS):
        directory = root / kind
        if not directory.is_dir():
            continue
        for path in sorted(directory.iterdir()):
            if path.name.startswith((".", "_")):
                continue
            found.append((Entry(kind, path.name), path))
    return found


def files(directory: Path) -> list[str]:
    return sorted(
        path.relative_to(directory).as_posix()
        for path in directory.rglob("*")
        if path.is_file() or path.is_symlink()
    )


def installed_files(directory: Path) -> list[str]:
    return [relative for relative in files(directory) if extras.installed(relative)]


def check_files(entry: Entry, directory: Path) -> list[str]:
    """The names, sizes and counts Strata accepts for the files it installs."""
    problems = []
    installed = installed_files(directory)
    for relative in files(directory):
        hidden = any(part.startswith((".", "_")) for part in relative.split("/"))
        if hidden and not relative.startswith("tests/") and "__pycache__" not in relative.split("/"):
            problems.append(f"{relative}: a name starting with . or _ is not installed; rename or remove it")
    sizes = {relative: (directory / relative).lstat().st_size for relative in installed}
    for relative, size in sizes.items():
        if len(relative) > extras.MAX_PATH_BYTES or not all(map(extras.FILE_NAME.match, relative.split("/"))):
            problems.append(f"{relative}: use at most {extras.MAX_PATH_BYTES} letters, digits and ._+- in a path")
        limit = extras.MAX_LOCALE_BYTES if relative.startswith("locales/") else extras.MAX_FILE_BYTES
        if size > limit:
            problems.append(f"{relative}: must be at most {limit // 1024} KiB")
        if entry.kind == INTEGRATIONS and not relative.startswith("locales/"):
            if "/" in relative:
                problems.append(f"{relative}: Strata installs no directory but locales/")
            elif len(relative) > extras.MAX_INTEGRATION_NAME_BYTES:
                problems.append(f"{relative}: the name must be at most {extras.MAX_INTEGRATION_NAME_BYTES} characters")
    locales = sum(relative.startswith("locales/") for relative in installed)
    if locales > extras.MAX_LOCALE_FILES:
        problems.append(f"locales/ must hold at most {extras.MAX_LOCALE_FILES} files")
    if entry.kind == PLUGINS and len(installed) > extras.MAX_PLUGIN_FILES:
        problems.append(f"must have at most {extras.MAX_PLUGIN_FILES} files, not counting README.md and tests/")
    if entry.kind == INTEGRATIONS and len(installed) - locales > extras.MAX_INTEGRATION_FILES:
        problems.append(f"must have at most {extras.MAX_INTEGRATION_FILES} files besides README.md, locales/ and tests/")
    if sum(sizes.values()) > extras.MAX_ENTRY_BYTES:
        problems.append(f"must be at most {extras.MAX_ENTRY_BYTES // 1024 // 1024} MiB")
    return problems


def check_common(entry: Entry, directory: Path, owners: dict[str, list[str]], reserved: set[str]) -> list[str]:
    problems = []
    if not directory.is_dir() or directory.is_symlink():
        return ["must be a directory"]
    for relative in files(directory):
        if (directory / relative).is_symlink():
            problems.append(f"{relative}: symlinks are not allowed")
    problems += check_files(entry, directory)
    if not (directory / "README.md").is_file():
        problems.append("README.md is missing")
    if not extras.entry_owners(owners, entry):
        problems.append(f"no line for /{entry.path}/ in .github/CODEOWNERS")
    if entry.id in reserved - extras.MOVED_FROM_STRATA:
        problems.append("Strata bundles an entry with this id")
    locales = directory / "locales"
    if locales.exists() and not locales.is_dir():
        problems.append("locales must be a directory")
    elif locales.exists():
        for path in sorted(locales.iterdir()):
            if not extras.LOCALE_FILE.match(path.name):
                problems.append(f"locales/{path.name}: expected <language>.json, such as de.json or pt-BR.json")
                continue
            try:
                table = json.loads(path.read_text())
            except (ValueError, UnicodeDecodeError) as error:
                problems.append(f"locales/{path.name}: {error}")
                continue
            if not isinstance(table, dict) or not all(
                isinstance(key, str) and isinstance(value, str) for key, value in table.items()
            ):
                problems.append(f"locales/{path.name}: must map English text to translated text")
                continue
            try:
                "".join(key + value for key, value in table.items()).encode()
            except UnicodeEncodeError:
                problems.append(f"locales/{path.name}: has text that is not valid Unicode")
    return problems


def check_text(
    label: str, manifest: dict, directory: Path, limits: dict[str, int], optional: str = ""
) -> list[str]:
    """The name and description, and their translations, as Strata's community list shows them."""
    problems = []
    for field, limit in limits.items():
        if field == optional and manifest.get(field, "") == "":
            continue
        if not extras.plain_text(manifest.get(field), limit):
            problems.append(f"{label} {field} must be one line of plain text, at most {limit} bytes")
    for path in sorted((directory / "locales").glob("*.json")):
        try:
            table = json.loads(path.read_text())
        except (ValueError, UnicodeDecodeError):
            continue  # check_common reports it
        for field, limit in extras.MAX_LISTED_BYTES.items():
            english = manifest.get(field)
            if not isinstance(table, dict) or not isinstance(english, str) or english not in table:
                continue
            if not extras.plain_text(table[english], limit):
                problems.append(
                    f"locales/{path.name}: the {field} must be one line of plain text, at most {limit} bytes"
                )
    return problems


def check_plugin(entry: Entry, directory: Path) -> list[str]:
    problems = []
    if not extras.PLUGIN_ID.match(entry.id):
        problems.append("directory name must be <author>.<name>, lowercase, such as you.csv-inspector")
    elif (
        entry.id.split(".", 1)[0] in extras.RESERVED_PLUGIN_NAMESPACES
        and entry.id not in extras.MOVED_FROM_STRATA
    ):
        problems.append("the strata. namespace is reserved for plugins made for Strata itself")
    try:
        manifest = extras.parse_toml((directory / "manifest.toml").read_text())
    except FileNotFoundError:
        return [*problems, "manifest.toml is missing"]
    except (ValueError, UnicodeDecodeError) as error:
        return [*problems, f"manifest.toml: {error}"]
    if manifest.get("id") != entry.id:
        problems.append(f"manifest id {manifest.get('id')!r} must match the directory name")
    if not isinstance(manifest.get("version"), str) or not manifest["version"].strip():
        problems.append("manifest version must be a non-empty string")
    problems += check_text("manifest", manifest, directory, extras.MAX_LISTED_BYTES, optional="description")
    if isinstance(manifest.get("version"), str) and parse_version(manifest["version"]) is None:
        problems.append("manifest version must be MAJOR.MINOR.PATCH, optionally with a -prerelease")
    api_version = manifest.get("api_version")
    if type(api_version) is not int or not 1 <= api_version <= extras.MAX_PLUGIN_API_VERSION:
        problems.append(f"manifest api_version must be an integer in 1..={extras.MAX_PLUGIN_API_VERSION}")
    kinds = manifest.get("kinds")
    if not isinstance(kinds, list) or not kinds:
        problems.append("manifest kinds must list at least one kind")
    if "default_enabled" in manifest:
        problems.append("default_enabled applies only to bundled plugins; remove it")
    for key in extras.LISTING_KEYS:
        if key in manifest:
            problems.append(
                f"manifest {key} belongs in {extras.LISTING_FILE}: Strata 1.5 and older refuse a manifest that has it"
            )
    entry_file = manifest.get("entry", "init.luau")
    if entry_file not in installed_files(directory):
        problems.append(f"entry script {entry_file!r} is not among the files Strata installs")
    for relative in files(directory):
        top = relative.split("/", 1)[0]
        if relative in PLUGIN_TOP_LEVEL_FILES or top in ("locales", "tests"):
            continue
        if Path(relative).suffix not in PLUGIN_FILE_SUFFIXES:
            problems.append(f"{relative}: plugins hold only manifest.toml, .luau modules, locales/ and tests/")
    return problems


def png_size(data: bytes) -> tuple[int, int] | None:
    if len(data) < 24 or data[:8] != b"\x89PNG\r\n\x1a\n" or data[12:16] != b"IHDR":
        return None
    return struct.unpack(">II", data[16:24])


def check_integration(entry: Entry, directory: Path, owners: dict[str, list[str]]) -> list[str]:
    problems = []
    if not extras.INTEGRATION_ID.match(entry.id):
        problems.append("directory name must be a lowercase slug of letters, digits and -")
    try:
        catalog = extras.parse_toml((directory / "catalog.toml").read_text())
    except FileNotFoundError:
        return [*problems, "catalog.toml is missing"]
    except (ValueError, UnicodeDecodeError) as error:
        return [*problems, f"catalog.toml: {error}"]
    if catalog.get("schema_version") != 1:
        problems.append("catalog schema_version must be 1")
    if catalog.get("id") != entry.id:
        problems.append(f"catalog id {catalog.get('id')!r} must match the directory name")
    problems += check_text("catalog", catalog, directory, extras.MAX_INTEGRATION_BYTES)
    for key in ("maintainer", "runtime", "entry"):
        if not isinstance(catalog.get(key), str) or not catalog[key].strip():
            problems.append(f"catalog {key} must be a non-empty string")
    if catalog.get("category") not in extras.INTEGRATION_CATEGORIES:
        problems.append(f"catalog category must be one of {', '.join(sorted(extras.INTEGRATION_CATEGORIES))}")
    for key in ("version", "min_strata"):
        if key in catalog and not extras.INTEGRATION_VERSION.match(str(catalog[key])):
            problems.append(f"catalog {key} must be MAJOR.MINOR.PATCH, optionally with -alpha.N, -beta.N or -rc.N")
    protocol = catalog.get("protocol", 1)
    if type(protocol) is not int or protocol < 1:
        problems.append("catalog protocol must be an integer, 1 or more")
    runtime = catalog.get("runtime")
    if isinstance(runtime, str) and "/" in runtime:
        problems.append("catalog runtime is an interpreter name, not a path")
    maintainer = catalog.get("maintainer")
    if isinstance(maintainer, str) and maintainer not in extras.entry_owners(owners, entry):
        problems.append(f"maintainer {maintainer!r} must be listed on the /{entry.path}/ line of .github/CODEOWNERS")
    installed = installed_files(directory)
    entry_file = catalog.get("entry")
    if isinstance(entry_file, str) and entry_file not in installed:
        problems.append(f"entry {entry_file!r} is not among the files Strata installs")
    for reserved in sorted(extras.INTEGRATION_RESERVED_FILES):
        if (directory / reserved).exists():
            problems.append(f"{reserved}: Strata writes this file on install; do not ship it")
    icons = catalog.get("icons") or {}
    if catalog.get("icon") is not None and catalog.get("icon") not in icons:
        problems.append("catalog icon must name an entry under [icons]")
    for icon, file in icons.items():
        path = directory / str(file)
        if file not in installed:
            problems.append(f"icon {icon}: {file} is not among the files Strata installs")
            continue
        data = path.read_bytes()
        size = png_size(data)
        if size is None:
            problems.append(f"icon {icon}: {file} is not a PNG")
        elif len(data) > MAX_ICON_BYTES or max(size) > MAX_ICON_SIDE:
            problems.append(f"icon {icon}: {file} must be at most {MAX_ICON_SIDE}×{MAX_ICON_SIDE} and 64 KiB")
    return problems


def check_status(root: Path) -> list[str]:
    path = root / extras.STATUS_FILE
    if not path.is_file():
        return []
    try:
        table = extras.load_status(path.read_text())
    except ValueError as error:
        return [f"{extras.STATUS_FILE}: {error}"]
    problems = []
    for entry_id, status in sorted(table.items()):
        exists = (root / extras.kind_of(entry_id) / entry_id).is_dir()
        if status == "unmaintained" and not exists:
            problems.append(f"{extras.STATUS_FILE}: {entry_id} is marked unmaintained but does not exist")
        if status == "removed" and exists:
            problems.append(f"{extras.STATUS_FILE}: {entry_id} is marked removed; delete its directory too")
    return problems


def check_listing(root: Path) -> list[str]:
    """Every plugin, and nothing else, is filed under a category and topics Strata shows."""
    path = root / extras.LISTING_FILE
    try:
        table = extras.load_listing(path.read_text()) if path.is_file() else {}
    except (ValueError, UnicodeDecodeError) as error:
        return [f"{extras.LISTING_FILE}: {error}"]
    plugins = {entry.id for entry, _ in entries(root) if entry.kind == PLUGINS}
    problems = [f"{entry_id} has no table; add one with its category" for entry_id in sorted(plugins - table.keys())]
    for entry_id, filed in sorted(table.items()):
        if entry_id not in plugins:
            problems.append(f"{entry_id} is not a plugin here; delete its table")
        problems += [f"{entry_id}: {problem}" for problem in extras.listing_problems(filed)]
    return [f"{extras.LISTING_FILE}: {problem}" for problem in problems]


def check(root: Path, reserved: set[str]) -> list[str]:
    owners_file = root / ".github" / "CODEOWNERS"
    owners = extras.codeowners(owners_file.read_text()) if owners_file.is_file() else {}
    problems = check_status(root) + check_listing(root)
    for entry, directory in entries(root):
        found = check_common(entry, directory, owners, reserved)
        if directory.is_dir():
            if entry.kind == PLUGINS:
                found += check_plugin(entry, directory)
            else:
                found += check_integration(entry, directory, owners)
        problems += [f"{entry.path}: {problem}" for problem in found]
    return problems


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parent.parent)
    parser.add_argument("--strata", type=Path, help="a checkout of lgse/strata, to reject bundled ids")
    arguments = parser.parse_args(argv)
    reserved = bundled_ids(arguments.strata) if arguments.strata else set()
    if arguments.strata and not reserved:
        print(f"no bundled entries found under {arguments.strata}", file=sys.stderr)
        return 2
    problems = check(arguments.root, reserved)
    for problem in problems:
        print(problem)
    count = len(entries(arguments.root))
    print(f"{count} entries checked, {len(problems)} problems", file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
