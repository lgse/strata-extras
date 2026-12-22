# Maintaining this repository

## Repository settings

- **Label:** create `core-approved`.
- **Core maintainers:** list them, one login per line, in
  `.github/core-maintainers`. `review-gate` accepts the label only from them.
  Anyone with triage access can add labels, so the list, not repository access,
  is what counts.
- **Labels:** the type labels `pr-policy.yml` applies (`feature`, `fix`,
  `performance`, `documentation`, `refactor`, `testing`, `build`, `ci`, `chore`,
  `deps`, `breaking`), which group the release notes.
- **Branch protection on `main`:** require a pull request, and require the
  status checks `entries`, `plugin-syntax`, `integrations`, `review-gate`,
  `Metadata policy` and `Visual evidence`.
  Leave **Require review from Code Owners** off: maintainers can't approve their
  own pull requests, and `review-gate` already applies the policy in
  CONTRIBUTING.md. Allow merging only by core maintainers.
- **Actions:** `review-gate` and `pr-policy` run on `pull_request_target`, so it can remove
  labels on pull requests from forks. It runs the base branch's scripts and only
  reads the pull request with git. Review any change to
  `.github/workflows/review-gate.yml` or `scripts/` with that in mind.

Check once, on a test pull request from a fork, that `review-gate` appears among
the pull request's checks and blocks merging until it passes.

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
when Strata raises its plugin API version.
