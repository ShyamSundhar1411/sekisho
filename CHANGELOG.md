# Changelog

All notable changes to sekisho are recorded here. The project follows
[Semantic Versioning](https://semver.org/): a new required input, a removed
input or a check that newly fails by default is a major release.

## [Unreleased]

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
