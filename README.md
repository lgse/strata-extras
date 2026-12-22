# Strata Extras

Community [plugins](https://github.com/lgse/strata/tree/main/docs/plugins) and
[integrations](https://github.com/lgse/strata/blob/main/integrations/README.md) for
[Strata](https://github.com/lgse/strata), the keyboard-first file manager.

Strata bundles a few plugins. This repository holds the rest, so they can be
added, fixed and released without waiting for a Strata release.

| | What it is | Runs as |
| --- | --- | --- |
| **Plugins** | Luau scripts that add file previews, folder annotations and List columns, and sidebar sections | A sandboxed Luau VM. A plugin runs only after you turn it on, and is turned off again if an update asks for more permissions. |
| **Integrations** | External file providers that add items to the context menu and **Send to…** | A program with **your user's permissions, unsandboxed**. Install only what you trust. |

## Installing

Strata will list this repository's entries under **Settings → Plugins** and
**Settings → Integrations** ([lgse/strata#3568](https://github.com/lgse/strata/issues/3568)).
Until then, copy an entry by hand:

- **Plugin:** copy `plugins/<id>/` to `~/.config/strata/plugins/<id>/`, then turn it
  on in **Settings → Plugins**, which lists what it asks for first.
- **Integration:** copy `integrations/<id>/` somewhere stable and register it as
  [docs/file-providers.md](https://github.com/lgse/strata/blob/main/docs/file-providers.md)
  describes, or point Strata's catalog at this repository while it runs:

  ```bash
  STRATA_INTEGRATION_CATALOG=/path/to/strata-extras/integrations strata
  ```

  then install it from **Settings → Integrations**.

Each entry's README lists what it needs installed.

## Layout

```text
plugins/<author>.<name>/   manifest.toml, init.luau, *.luau, locales/, tests/, README.md
integrations/<id>/         catalog.toml, the provider program, locales/, tests/, README.md
status.toml                entries that are unmaintained or removed
listing.toml               the category and topics Strata lists each plugin under
scripts/                   checks, the index builder and the review gate
```

Every release attaches an `index.json` that lists each entry with its version,
API or protocol version, the permissions a plugin asks for, its category and
topics, and a SHA-256 hash of every installed file.

## Versions and updates

Each entry has its own version: a plugin's SemVer `version` in its manifest
(raised with every change), and for integrations the hash of their files, with an
optional `version` to show. Once a day, when anything changed, a dated release
publishes a new `index.json`. Strata compares it with what you have installed and
asks before it updates an entry, unless you let it install plugin updates that ask
for no new permissions.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). In short: one directory per entry, a
README, tests, and a line in `.github/CODEOWNERS` naming you as its maintainer.

## License

[MIT](LICENSE), unless an entry's own `LICENSE` file says otherwise.
