# Changelog

All notable changes to sekisho are recorded here. The project follows
[Semantic Versioning](https://semver.org/): a new required input, a removed
input or a check that newly fails by default is a major release.

## [Unreleased]

## [1.1.0] - 2026-12-26

### Added

- `gate.yml`: a reusable gate that folds sekisho and your own jobs, in any
  language, into one required check, with `allowed-failures` and `must-run`.
- The gate tables every check's result on the run's summary page.
- Findings from gitleaks, osv-scanner, Semgrep, actionlint, zizmor, gofmt and
  ruff are annotated on the pull request diff.
- `scripts/local.sh` runs the same checks on your machine.
- `tests/negative.sh` proves each check fails on a planted defect; the
  self-test requires it.
- `docs/troubleshooting.md`, `SECURITY.md`, `CONTRIBUTING.md`, an OpenSSF
  Scorecard workflow and a release workflow that moves the `v1` tag.

### Changed

- Every check now runs from a script in `scripts/checks`. Inputs, outputs and
  job names are unchanged.
- Semgrep falls back to the same pinned version through uv when Docker is not
  available (local runs).
- The gate fails on a job result it does not recognise.

## [1.0.0] - 2026-12-26

First release.

- Reusable `workflow_call` workflow that finds every Python, Go and Rust
  project in the calling repository, monorepos and uv or Cargo workspaces
  included.
- Repository-wide checks: file hygiene, gitleaks, osv-scanner, Semgrep CE,
  actionlint and zizmor, and the repository's own pre-commit config.
- Python: ruff (without a pre-commit config), mypy where configured, pytest
  via uv on every supported Python version, and a wheel build checked with
  twine and imported in a clean virtualenv.
- Go: gofmt, go vet, golangci-lint, govulncheck, `go test -race` and
  `go build`.
- Rust: `cargo fmt --check`, `cargo clippy -D warnings`, `cargo test` and
  `cargo build`.
- A single `gate` job to require in branch protection.
- Every action pinned to a commit, every binary tool checked against a
  SHA-256, Python tools hash-locked, the Semgrep image pinned by digest.
- `templates/publish-pypi.yml`: a tag-triggered PyPI release with trusted
  publishing, attestations and release notes from the changelog.
