# Contributing to Strata Extras

Thanks for extending Strata. Each entry here is maintained by the person who
added it; the core maintainers review new entries and anything that could reach
further than before. Propose a new entry in an issue first, so nobody builds the
same thing twice and the core maintainers can raise concerns early.

## Development setup

You need:

- [Strata](https://github.com/lgse/strata) 1.5 or later, to try your entry.
- Python 3.11 or later, for the repository checks and integration tests.
- For plugins, [Luau](https://github.com/luau-lang/luau/releases) (`luau` and `luau-compile`)
  and optionally [luau-lsp](https://github.com/JohnnyMorganz/luau-lsp/releases)
  for type checking, plus a checkout of the Strata repository for
  `types/strata.d.luau`.

Try a plugin by copying it to `~/.config/strata/plugins/<id>/` and turning it on
in **Settings → Plugins**; Strata reloads it whenever you save. Try an
integration by pointing Strata's catalog at this repository and installing it
from **Settings → Integrations**:

```bash
STRATA_INTEGRATION_CATALOG=/path/to/strata-extras/integrations strata
```

## Branching and pull requests

All changes to `main` go through a pull request. The normal process is:

1. Create or select a GitHub issue and assign it before starting work.
2. Update your local `main`, then create a branch from it.
3. Name the branch `<type>/<issue-number>-<short-kebab-description>`, such as `feat/12-csv-inspector` or `fix/42-kdeconnect-timeout`.
4. Make focused Conventional Commits and push the branch.
5. Open a pull request that references the issue and wait for CI.
6. A maintainer tests the pull request before it is merged. Do not push directly to `main`.

Use the Conventional Commit form for commit messages and pull request titles,
with the entry id as the scope when you change an entry:

```text
<type>(optional-scope): <imperative description>
```

Common types are `feat`, `fix`, `docs`, `refactor`, `test`, `perf`, `build`, `ci`, and `chore`. Examples:

```text
feat(alice.csv-inspector): add a plugin that previews CSV files
fix(example): stop the provider when the daemon goes away
```

Use `!` after the type or scope and add a `BREAKING CHANGE:` footer when a change is incompatible. Keep unrelated changes in separate commits.

Commits must be authored by the contributor submitting them. Do not submit
commits authored or co-authored by an AI coding agent. If an agent created
commits, remove them and recreate the changes and commits as your own work under
your own identity before opening or updating the pull request.

## Screenshots and video

**A pull request that adds or changes a plugin must show it working.** Drag
screenshots or a short video of the plugin in Strata into the **Visual
evidence** section of the pull request description; GitHub uploads them and
inserts the links. Show what a user sees: the preview, the column or badges,
the sidebar section, and the plugin's row in **Settings → Plugins** with what it
asks for. The `Visual evidence` check fails until the section has them, and
reruns when you edit the description. Changes to only a plugin's README, tests
or translations are exempt.

For integrations, show the menu items or **Send to…** entries when they change.

Upload media through the GitHub editor or with
`gh pr create`/`gh pr edit --attach <file>`; do not commit screenshots or videos to
the repository.

## Adding a plugin

1. Read the [plugin walkthrough](https://github.com/lgse/strata/blob/main/docs/plugins/walkthrough.md)
   and the [reference](https://github.com/lgse/strata/blob/main/docs/plugins/reference.md).
   Strata's [bundled plugins](https://github.com/lgse/strata/tree/main/data/plugins)
   are good examples.
2. Create `plugins/<author>.<name>/`, where `<author>` is your GitHub login or
   another name you own, lowercase, such as `plugins/alice.csv-inspector/`. The
   manifest `id` must match the directory. `strata.` is
   reserved for plugins that came with Strata.
3. A plugin holds `manifest.toml`, `.luau` modules, `README.md`, optionally
   `LICENSE`, `locales/` and `tests/`. Nothing else is installed or allowed.
4. Ask for the least you need. Every capability, program, mount scope, socket
   and request path is shown to users before they turn the plugin on.
5. Start at `version = "0.1.0"` or `"1.0.0"`, and do not set `default_enabled`;
   it applies only to bundled plugins.
6. File the plugin in [`listing.toml`](listing.toml), in a table named after its
   id, keeping the tables sorted:

   ```toml
   ["alice.csv-inspector"]
   category = "documents"
   topics = ["csv", "tables"]
   ```

   **Settings → Plugins** groups plugins by `category`, which is one of
   `developer`, `network`, `media`, `documents`, `security`, `system` and
   `other`. `topics` are optional: up to five words that Strata shows on the
   plugin, searches, and filters by, each 1 to 24 lowercase letters, digits and
   hyphens. Name what the plugin works with, such as a file format or a
   service, not what every plugin is. Do not put either key in `manifest.toml`:
   Strata 1.5 and older refuse a manifest with a key they do not know.

## Adding an integration

1. Read [integrations/README.md](https://github.com/lgse/strata/blob/main/integrations/README.md)
   and the [provider protocol](https://github.com/lgse/strata/blob/main/docs/file-providers.md).
   Strata's [bundled integrations](https://github.com/lgse/strata/tree/main/integrations)
   are good examples.
2. Create `integrations/<id>/` with a lowercase slug id. The catalog rules,
   requirements and icon limits are the same as for bundled entries.
3. Integrations run unsandboxed with the user's permissions. Follow the policy
   in Strata's integrations README: a working Linux client or API, the documented
   protocol only, no file contents read to draw menus, no selected paths in logs,
   and tests that run against a mock or local service with no network.
4. Do not ship `provider.json`, `catalog-install.json` or `disabled`; Strata
   writes them on install.

## Every entry

- **README.md** saying what it does, what it needs installed, and how to test it.
- **A CODEOWNERS line** in `.github/CODEOWNERS`, keeping the list sorted:
  `/plugins/<id>/ @you`. An integration's `maintainer` must be on its line.
- **Tests** under `tests/`. Integration tests run with
  `python3 scripts/integration_tests.py`; list Ubuntu packages they need in
  `tests/apt-packages.txt`. Plugin tests are `tests/test_*.luau` files that load
  the plugin with `require("../entry")` and give it stand-ins for the parts of
  Strata it uses, as
  [`strata.tailscale-sftp`](plugins/strata.tailscale-sftp/tests/test_sidebar.luau)
  does. They run with `python3 scripts/plugin_tests.py`, which needs `luau`.
- **Translations** are optional. English is the default. Add `locales/<lang>.json`
  mapping each English string to its translation, in the same format as Strata's
  [data/locales](https://github.com/lgse/strata/tree/main/data/locales); use the
  same language tags, such as `de` or `pt-BR`. A file can be 64 KiB, and an entry
  can have 64 of them. Translate the entry's `name` and `description` too: Strata
  shows them in the community list, each on one line, a name up to 256 bytes and a
  description up to 1600. Releases up to 1.5.0 show entries in English.
  Never copy English in as a placeholder.
- **Plain file names.** Use letters, digits and `._+-`, not starting with `.` or
  `_`, and no symbolic links. A
  file can be 1 MiB. A plugin can have 128 files; an integration 32, all at its top
  level, besides `locales/`.
- **An id Strata doesn't bundle.** CI rejects ids that Strata ships,
  except those of the three entries that moved here from it.

## Versions

Each entry has its own version; the repository's dated releases only publish
the index of whatever is on `main`.

- **Plugins** use SemVer in `manifest.toml`. Raise `version` in the same pull
  request as any change to the plugin's installed files, including
  translations; README and test changes need no bump. Patch for fixes, minor for
  new features, major when settings or behavior change incompatibly. CI rejects
  a change without a bump.
- **`api_version`** says which plugin API the plugin needs. Strata hides an
  update that needs a newer API than it has, until the user updates Strata.
- **Integrations** can set `version` in `catalog.toml`, as `MAJOR.MINOR.PATCH`
  with an optional `-alpha.N`, `-beta.N` or `-rc.N`. Strata compares file hashes to
  detect an update and shows the version. Once an integration has one, CI requires
  a higher version with every change to its installed files.

## Required checks

Before opening a pull request:

```bash
python3 scripts/check_entries.py                       # this repository's rules
python3 scripts/check_entries.py --strata ../strata    # also reject bundled ids
python3 scripts/check_versions.py --base origin/main   # version bumps
python3 scripts/integration_tests.py                   # integration tests
python3 scripts/plugin_tests.py                        # plugin tests
```

For plugins, check syntax with `luau-compile --null`, and types with:

```bash
luau-lsp analyze --platform=standard --definitions=/path/to/strata/types/strata.d.luau plugins/you.thing/*.luau
```

CI runs all of these. It reports type errors without failing, because Strata's
own bundled plugins don't type-check cleanly yet. Strata releases after 1.5.0 can
check an entry the way they load it, with `strata --check-plugin <directory>` and
`strata --check-integration <directory>`; CI will run them once such a release is
out. If you change `scripts/`, also run
`python3 -m unittest discover -s scripts/tests`.

## Review

The `review-gate` check decides whether a pull request needs a core
maintainer's review:

| Change | Core review |
| --- | --- |
| A plugin's maintainer updates it and asks for nothing new | Not needed |
| A plugin update asks for a new capability, program, scope, socket or request path | Needed |
| Someone other than the maintainer changes a plugin | Needed |
| A new or removed entry | Needed |
| Any change to an integration | Needed (they run unsandboxed) |
| Anything outside `plugins/` and `integrations/`, such as a plugin's category or topics in `listing.toml` | Needed |

A core maintainer approves by adding the `core-approved` label. A new push
removes the label, so the approval always covers the latest commit. A core
maintainer still merges every pull request.

## Maintenance

Maintainers answer issues about their entries. An entry that breaks and stays
broken for a Strata release cycle is marked unmaintained, and removed after the
next one:

1. **Unmaintained:** add `"<id>" = "unmaintained"` to `status.toml`. Strata shows
   a notice on installed copies.
2. **Removed:** delete the entry's directory and change its line to
   `"<id>" = "removed"`. Strata tells users who have it installed and leaves
   their copy in place; it is never uninstalled for them.

A maintainer can take an unmaintained entry back by fixing it and deleting its
line.
