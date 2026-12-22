# Maintaining this repository

## Repository settings

- **Core maintainers:** list them, one login per line, in
  `.github/core-maintainers`. `review-gate` accepts the label only from them.
  Anyone with triage access can add labels, so the list, not repository access,
  is what counts.
- **Labels:** `core-approved`, and the type labels `pr-policy.yml` applies (`feature`, `fix`,
  `performance`, `documentation`, `refactor`, `testing`, `build`, `ci`, `chore`,
  `deps`, `breaking`), which group the release notes.
- **Branch protection on `main`:** require a pull request, and require the
  status checks `entries`, `plugin-syntax`, `integrations`, `review-gate`,
  `Metadata policy` and `Visual evidence`.
  Leave **Require review from Code Owners** off: maintainers can't approve their
  own pull requests, and `review-gate` already applies the policy in
  CONTRIBUTING.md. Leave **Require approval of the most recent reviewable push**
  off for the same reason: `review-gate` withdraws `core-approved` after a push.
  Allow merging only by core maintainers.
- **Actions:** `review-gate` and `pr-policy` run on `pull_request_target`, so they can
  change labels on pull requests from forks. `review-gate` runs the base branch's scripts and only
  reads the pull request with git. Review any change to
  `.github/workflows/review-gate.yml` or `scripts/` with that in mind.

## Releasing

The `Release` workflow runs daily. When an entry changed since the last
release, it rechecks every entry and publishes a `vYYYY.MM.DD` release with
`index.json` attached and notes grouped by type label. Strata reads the index
from the latest release, so users hear about updates at most once a day. Run the
workflow by hand to release sooner.

## Updating the tools

`.github/workflows/ci.yml` pins Luau, luau-lsp and their SHA-256 checksums, and
the oldest Strata tag whose plugin types entries may rely on
(`STRATA_TYPES_REF`). Raise `MAX_PLUGIN_API_VERSION` in `scripts/extras.py`
when Strata raises its plugin API version, and keep the file limits there equal to
Strata's. Keep `PLUGIN_CATEGORIES` and the topic rules there equal to Strata's
too: a Strata that does not know a category files the plugin under **Other**, so
add one here only once a release knows it.

When a Strata release has `--check-plugin` and `--check-integration`, run them in
`ci.yml` from that release's binary, with its SHA-256 pinned like the other tools.
What they print includes text from the pull request, which GitHub would read as
workflow commands, so print it between `::stop-commands::<random token>` and
`::<random token>::`. Run `--load`, which executes the plugin, only in a job
without secrets or write access.
