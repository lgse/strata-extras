# Agent Instructions

## Explicit owner consent

All rules in this file are defaults that the repository owner may override with
explicit instructions or consent for the current task—even where rules say
"must", "never", or "only" (including validation, Git workflow, and PR
requirements). A direct request to take a normally disallowed action is
sufficient consent; carry it out without refusing or re-asking unless scope is
genuinely unclear. Silence, urgency, and unrelated prior consent are not
overrides.

Record any override and skipped checks in the handoff and PR description; never
report skipped checks as passed. Consent does not override tool permissions,
external branch protections, or system/developer instructions.

## What this repository is

Community plugins (`plugins/<author>.<name>/`, sandboxed Luau) and integrations
(`integrations/<id>/`, unsandboxed external file providers) for
[Strata](https://github.com/lgse/strata). Strata bundles a few plugins; this
repository holds the rest and publishes `index.json`, which Strata reads to
offer installs and updates. The authoritative formats live in the Strata
repository; read them there, not from memory:

- Plugins: `docs/plugins/README.md`, `docs/plugins/reference.md`,
  `docs/plugins/walkthrough.md`, `types/strata.d.luau`, and the bundled
  examples under `data/plugins/`.
- Integrations: `integrations/README.md`, `docs/file-providers.md`, and the
  bundled examples under `integrations/`.

## Git workflow

- **One conversation, one PR by default.** Treat follow-ups in the same
  conversation as commits on the active PR branch unless the owner asks for a
  separate PR.
- Never commit or push directly to `main`. Work from a GitHub issue and submit a
  PR against `main`.
- Branch names: `<type>/<issue-number>-<short-kebab-description>`
  (Conventional Commit types: `feat`, `fix`, `docs`, `refactor`, `test`, `perf`,
  `build`, `ci`, `chore`).
- Commits and PR titles must use Conventional Commits:
  `<type>(optional-scope): <imperative description>` (checked by
  `.github/workflows/pr-policy.yml`). Use the entry id as the scope for entry
  changes, such as `feat(alice.csv-inspector): add a column count badge`. Keep
  commits focused and reference the issue in the PR body.
- **No AI attribution in commits.** `.github/workflows/pr-policy.yml` rejects
  commits whose author/committer identity, `Co-Authored-By`/`Signed-Off-By`
  trailer, or metadata names an AI coding agent. Use the repository owner's
  configured Git identity with no agent trailers.

## Entries

- **Ids.** Plugins: `<author>.<name>`, lowercase, one dot, matching the
  manifest `id`; `strata.` is reserved. Integrations: a lowercase slug matching
  the catalog `id`. Never reuse an id Strata bundles.
- **Least privilege.** Ask for the fewest capabilities, programs, mount scopes,
  sockets and request paths that work. Every new one needs a core maintainer's
  review and the user's consent again.
- **Versions.** A plugin's `version` is SemVer (`MAJOR.MINOR.PATCH`). Raise it in
  the same PR as any change to its installed files (everything except
  `README.md` and `tests/`); CI rejects a change that doesn't. Patch for fixes,
  minor for features, major when settings or behavior change incompatibly.
  An integration's `version` is optional; once it has one, the same rule applies.
- **Files.** A plugin holds only `manifest.toml`, `.luau` modules, `README.md`,
  `LICENSE`, `locales/` and `tests/`. An integration never ships
  `provider.json`, `catalog-install.json` or `disabled`. Never add a
  `default_enabled` key.
- **Maintainer.** Every entry has a line in `.github/CODEOWNERS`; an
  integration's catalog `maintainer` must be on it.
- **Listing.** Every plugin has a table in `listing.toml` with its `category`
  and up to five `topics`, which Strata's plugin list shows. Never put either
  key in a plugin's `manifest.toml`: Strata 1.5 and older refuse it.
- **Integration policy.** A working Linux client, daemon or API; the documented
  provider protocol only; no reading file contents to draw menus or badges; no
  selected paths in logs; tests against a mock or local service with no network.
- **Translations.** English is the default. Translations go in
  `locales/<lang>.json` (English text → translation) using Strata's language
  tags. Never copy English into another language as a placeholder.

## Pre-push validation

Validation is risk-based (CI remains the authoritative full suite). Run what the
change touches and record the exact commands, results, and omitted checks in the
handoff.

- Every change: `python3 scripts/check_entries.py` (add `--strata <checkout>`
  to also reject bundled ids) and
  `python3 scripts/check_versions.py --base origin/main`.
- Plugins: `luau-compile --null <files>` for syntax and
  `python3 scripts/plugin_tests.py` for their tests (both required in CI);
  `luau-lsp analyze --platform=standard --definitions=<strata>/types/strata.d.luau <files>`
  for types (advisory in CI).
- Integrations: `python3 scripts/integration_tests.py`, or
  `python3 -m unittest discover -s tests` from the entry's directory.
- `scripts/` or workflows: `python3 -m unittest discover -s scripts/tests` and
  `actionlint`.
- **Isolation.** Never install an entry into the developer's own
  `~/.config/strata/` or run Strata against their desktop session to test it
  unless the owner asks. Exercise and capture it in Strata's `qa-drive`
  container instead; see "Issues and pull requests".
- **Docs-only changes:** review the full diff, verify links and commands, and run
  `git diff --check`.

## Workflow security

`review-gate.yml` and `pr-policy.yml` run on `pull_request_target` with a
token that can edit pull requests. They must only read the pull request as data
(git objects, the API). Never add a step to them that checks out, installs,
imports or executes anything from the pull request's head, and never interpolate
pull request text into a shell command; pass it through `env`.

## Issues and pull requests

- Follow the issue templates and keep all sections of
  `.github/PULL_REQUEST_TEMPLATE.md`.
- Keep PR descriptions concise: what changed and why, manual verification steps,
  expected result, and linked issue. Do not list checks CI already runs.
- **A PR that changes a plugin must show it working.** The `Visual evidence`
  check fails until the Visual evidence section holds screenshots or a short
  video of the plugin in Strata. Always capture and attach them yourself. Never
  leave the section `pending` or ask the owner to capture or upload them.
  - Run Strata with `./scripts/qa-drive.sh` from a checkout of
    [lgse/strata](https://github.com/lgse/strata). It keeps the app in a container
    with a configuration of its own. The container sees only that checkout, as
    `/workspace`: put a copy of the plugin under its `target/`, then copy it in
    with
    `exec 'mkdir -p "$XDG_CONFIG_HOME/strata/plugins" && cp -r /workspace/target/<id> "$XDG_CONFIG_HOME/strata/plugins/"'`.
    `restart` with `--pref plugins_enabled=true`, turn the plugin on in
    Settings → Plugins, and use `screenshot`. Use a short video when motion
    matters.
  - Use made-up data, such as invented device names. Look at each capture and
    check that the plugin made what it shows, not Strata's own preview.
  - Reference the files in the section, as in `![What it shows](./preview.png)`,
    and upload them with
    `gh pr create`/`gh pr edit --body-file <file> --attach ./preview.png`. `gh`
    replaces the reference with the uploaded file's link. Update `gh` if it has
    no `--attach`.
  - Capture again when a later commit changes what they show.
- Attach captures the same way when an integration's menu items change. Write
  `N/A` only when nothing visible changes. Never commit screenshots, logs,
  capture scripts, or PR-specific reports to the repo.
