# SPDX-License-Identifier: MIT
"""Shared rules for the entries in this repository.

The authoritative validation lives in Strata itself: `strata --check-plugin` and
`strata --check-integration` (lgse/strata#3567). Until a release has them, these
checks cover the repository's own policy plus the rules most likely to be broken.
"""

from __future__ import annotations

from dataclasses import dataclass
import re
import tomllib
import unicodedata

PLUGINS = "plugins"
INTEGRATIONS = "integrations"

# Highest plugin api_version the newest Strata release accepts. Raise it when
# Strata raises CURRENT_PLUGIN_API_VERSION.
MAX_PLUGIN_API_VERSION = 3

# The patterns here end in `\Z`: `$` would let a final newline through.

# `<author>.<name>`: lowercase, one dot. Strata accepts more, but a fixed shape
# keeps ids unique per author and leaves `strata.` to first-party plugins.
PLUGIN_ID = re.compile(r"^[a-z0-9][a-z0-9-]*\.[a-z0-9][a-z0-9-]*\Z")
RESERVED_PLUGIN_NAMESPACES = {"strata"}

# Entries that moved here from Strata (lgse/strata#3586). They keep the ids they had there,
# which Strata's `main` may still bundle.
MOVED_FROM_STRATA = {
    "kdeconnect",
    "localsend",
    "strata.tailscale-sftp",
}

# Strata's provider slug (ASCII alphanumerics and `-`, at most 64 bytes),
# narrowed to lowercase.
INTEGRATION_ID = re.compile(r"^[a-z0-9][a-z0-9-]{0,63}\Z")
INTEGRATION_CATEGORIES = {"cloud", "devices", "version-control", "other"}
INTEGRATION_VERSION = re.compile(r"^(0|[1-9]\d*)(\.(0|[1-9]\d*)){2}(-(alpha|beta|rc)\.(0|[1-9]\d*))?\Z")
# Strata writes these into an installed integration itself.
INTEGRATION_RESERVED_FILES = {"provider.json", "catalog-install.json", "disabled"}

LOCALE_FILE = re.compile(r"^[a-z]{2,3}(-[A-Z]{2}|-[A-Z][a-z]{3})?\.json\Z")

# Strata refuses an entry whose installed files break these.
FILE_NAME = re.compile(r"^[A-Za-z0-9_+-][A-Za-z0-9._+-]*\Z")
MAX_PATH_BYTES = 200
MAX_INTEGRATION_NAME_BYTES = 64
MAX_FILE_BYTES = 1024 * 1024
MAX_ENTRY_BYTES = 16 * MAX_FILE_BYTES
MAX_PLUGIN_FILES = 128
MAX_INTEGRATION_FILES = 32  # besides locales/
MAX_LOCALE_FILES = 64
MAX_LOCALE_BYTES = 64 * 1024
# Strata reads no index longer than this.
MAX_INDEX_BYTES = 8 * 1024 * 1024

# Past these, Strata's community list leaves the entry out, or shows a translation in English.
MAX_LISTED_BYTES = {"name": 256, "description": 1600}
# Past these, or with a translation past those above, Strata refuses to install an integration.
MAX_INTEGRATION_BYTES = {"name": 64, "description": 400}

# Files that document or test an entry but are not installed.
NOT_INSTALLED_FILES = {"README.md"}
NOT_INSTALLED_DIRECTORIES = {"tests"}


@dataclass(frozen=True)
class Entry:
    kind: str  # PLUGINS or INTEGRATIONS
    id: str

    @property
    def path(self) -> str:
        return f"{self.kind}/{self.id}"

    @property
    def manifest(self) -> str:
        return "manifest.toml" if self.kind == PLUGINS else "catalog.toml"


def entry_of(path: str) -> Entry | None:
    """The entry a repository path belongs to, if any."""
    parts = path.split("/")
    if len(parts) >= 3 and parts[0] in (PLUGINS, INTEGRATIONS) and parts[1]:
        return Entry(parts[0], parts[1])
    return None


def installed(relative: str) -> bool:
    """Whether a file inside an entry is copied into the user's install."""
    first = relative.split("/", 1)[0]
    if relative in NOT_INSTALLED_FILES or first in NOT_INSTALLED_DIRECTORIES:
        return False
    return not any(part.startswith((".", "_")) for part in relative.split("/"))


def plain_text(text: object, limit: int) -> bool:
    """Whether Strata shows `text`: not blank, no control characters, at most `limit` bytes."""
    if not isinstance(text, str) or not text.strip():
        return False
    try:
        size = len(text.encode())
    except UnicodeEncodeError:  # half a surrogate pair, which JSON can spell
        return False
    return size <= limit and not any(unicodedata.category(character) == "Cc" for character in text)


def parse_toml(text: str) -> dict:
    return tomllib.loads(text)


def capability(name: str) -> str:
    """Strata's capability name for a manifest value, accepting its aliases."""
    return re.sub(r"(?<!^)(?=[A-Z])", "_", name).lower()


def grants(manifest: dict) -> set[str]:
    """What turning a user plugin on records under `granted` in plugins.toml.

    Mirrors "Consent for user plugins" in Strata's plugin reference. A manifest
    asking for an entry its previous version lacked needs the user's consent
    again, and in this repository a core maintainer's review.
    """
    result = {"run"}
    capabilities = {capability(str(value)) for value in manifest.get("capabilities", [])}
    result |= capabilities
    process = manifest.get("process") or {}
    if "process" in capabilities:
        result |= {f"process:{program}" for program in process.get("allowed_programs", [])}
        scope = process.get("scope", "active_file")
        if scope in ("directory", "ancestor_root"):
            result.add(f"process-scope:{scope}")
        if scope == "ancestor_root":
            markers = (manifest.get("annotations") or {}).get("ancestor_markers", [])
            result |= {f"process-root:{marker}" for marker in markers}
    unix_http = manifest.get("unix_http") or {}
    if "unix_http" in capabilities:
        result |= {f"unix-socket:{path}" for path in unix_http.get("allowed_sockets", [])}
        result |= {f"unix-path:{path}" for path in unix_http.get("allowed_paths", [])}
    return result


STATUS_FILE = "status.toml"
STATUSES = {"unmaintained", "removed"}


def kind_of(entry_id: str) -> str:
    """Plugin ids always contain a dot; integration slugs never do."""
    return PLUGINS if "." in entry_id else INTEGRATIONS


def load_status(text: str) -> dict[str, str]:
    """`status.toml`: entry id → "unmaintained" or "removed"."""
    table = parse_toml(text)
    for entry_id, status in table.items():
        if status not in STATUSES:
            raise ValueError(f"{entry_id}: status must be one of {', '.join(sorted(STATUSES))}")
    return table


LISTING_FILE = "listing.toml"
# What Strata's plugin list files a plugin under; keep these equal to `PluginCategory`,
# `MAX_TOPICS` and `is_valid_topic` in its strata-plugin-ir crate.
PLUGIN_CATEGORIES = ("developer", "network", "media", "documents", "security", "system", "other")
MAX_TOPICS = 5
TOPIC = re.compile(r"^[a-z0-9]([a-z0-9-]{0,22}[a-z0-9])?\Z")
LISTING_KEYS = ("category", "topics")


def load_listing(text: str) -> dict[str, dict]:
    """`listing.toml`: plugin id → its `category` and `topics`."""
    table = parse_toml(text)
    for entry_id, filed in table.items():
        if not isinstance(filed, dict):
            raise ValueError(f"{entry_id}: must be a table with a category")
    return table


def listing_problems(filed: dict) -> list[str]:
    """What Strata would not show as written.

    It files a category it does not know under "other" and leaves out a topic that
    does not fit, so neither would fail anywhere else.
    """
    problems = []
    unknown = sorted(filed.keys() - set(LISTING_KEYS))
    if unknown:
        problems.append(f"has only {' and '.join(LISTING_KEYS)}, not {', '.join(unknown)}")
    if filed.get("category") not in PLUGIN_CATEGORIES:
        problems.append(f"category must be one of {', '.join(PLUGIN_CATEGORIES)}")
    topics = filed.get("topics", [])
    if not isinstance(topics, list) or len(topics) > MAX_TOPICS:
        return [*problems, f"topics must be a list of at most {MAX_TOPICS}"]
    for topic in topics:
        if not isinstance(topic, str) or not TOPIC.match(topic):
            problems.append(
                f"topic {topic!r} must be 1 to 24 lowercase letters, digits and hyphens,"
                " starting and ending with a letter or digit"
            )
    if any(topics.count(topic) > 1 for topic in topics):
        problems.append("topics must not repeat")
    return problems


def codeowners(text: str) -> dict[str, list[str]]:
    """Owners by pattern, logins without the leading `@`."""
    owners: dict[str, list[str]] = {}
    for line in text.splitlines():
        line = line.split("#", 1)[0].strip()
        if not line:
            continue
        pattern, *names = line.split()
        owners[pattern] = [name.lstrip("@") for name in names]
    return owners


def entry_owners(table: dict[str, list[str]], entry: Entry) -> list[str]:
    return table.get(f"/{entry.path}/", [])


def core_maintainers(text: str) -> set[str]:
    return {
        line.strip().lstrip("@")
        for line in text.splitlines()
        if line.strip() and not line.lstrip().startswith("#")
    }
