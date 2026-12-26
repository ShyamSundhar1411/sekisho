# Contributing

Thanks for helping. Issues and pull requests are welcome. For anything larger
than a fix, open an issue first so we can agree on the approach.

## Principles

- **Free tools on standard runners.** No paid services, accounts or tokens
  beyond the workflow's own `GITHUB_TOKEN`.
- **Everything pinned.** Actions by commit SHA, binaries by SHA-256 in
  `tools.lock`, Python tools by hash in `tools/python/uv.lock`, images by
  digest.
- **Logic in scripts, wiring in YAML.** Each check lives in
  `scripts/checks/<name>.sh` and reads `SEKISHO_*` variables, so it runs the
  same in CI, in `scripts/local.sh` and in the tests. Inputs reach scripts
  through `env:`, never by `${{ }}` inside `run:`.
- **Least privilege.** `permissions: {}` at the top, the minimum per job,
  `persist-credentials: false` on every checkout.
- **Compatible by default.** A new required input, a removed input or a check
  that newly fails by default is a major release.

## Running the tests

```sh
python3 -m unittest discover -s tests          # unit tests for the Python scripts
bash tests/negative.sh                         # each check fails on a planted defect
shellcheck scripts/*.sh scripts/checks/*.sh tests/*.sh
SEKISHO_EXCLUDE=tools scripts/local.sh         # every check against the fixtures
```

`negative.sh` needs uv, Go and Rust, and network access for osv-scanner and
Semgrep. Name cases to run only those: `bash tests/negative.sh go-fmt sast`.

## Adding or changing a check

1. Put the logic in `scripts/checks/`, sourcing `lib.sh` for tool installs,
   annotations and log groups.
2. Wire it into `.github/workflows/ci.yml` with an input to switch it off, and
   add the job to the `gate` job's `needs`.
3. Add a case to `tests/negative.sh` that plants a defect and requires the
   check to fail and name it.
4. Document the input in `README.md`, add anything surprising to
   `docs/troubleshooting.md`, and note the change under `[Unreleased]` in
   `CHANGELOG.md`.

To add or update a binary tool, use `scripts/update_tools.py` (see the README)
rather than editing `tools.lock` by hand.

## Commits and pull requests

Commits follow [Conventional Commits](https://www.conventionalcommits.org/)
(`feat(ci): ...`, `fix(scripts): ...`, `docs: ...`), one logical change
each. The self-test must pass before a pull request is merged.
