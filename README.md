# sekisho

[![self-test](https://github.com/ShyamSundhar1411/sekisho/actions/workflows/self-test.yml/badge.svg)](https://github.com/ShyamSundhar1411/sekisho/actions/workflows/self-test.yml)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/ShyamSundhar1411/sekisho/badge)](https://scorecard.dev/viewer/?uri=github.com/ShyamSundhar1411/sekisho)

Reusable GitHub Actions CI behind one required check. Call it with a few
lines and it:

- runs security and hygiene checks on **any repository, in any language**:
  secrets, known-vulnerable dependencies in every lock file (npm, Maven,
  Bundler, Composer, uv, Go modules, Cargo and more), Semgrep, file hygiene
  and workflow linting;
- finds every project in **Python, Go, Rust, JavaScript/TypeScript,
  Java/Kotlin, .NET, Ruby, PHP, Elixir, Swift, C/C++ (CMake) and
  Dart/Flutter**, monorepos included, sets up its toolchain, installs its
  dependencies from the lock file, and formats, lints, tests and builds it;
- folds in **your own jobs** for anything else (a Docker build, end-to-end
  tests, a language not listed) with [`gate.yml`](#adding-your-own-jobs), so
  one `gate` check stays the only one you require.

Free tools on GitHub's standard runners only, every action pinned to a commit
and every downloaded binary checked against a SHA-256.

> A *sekisho* (関所) was a checkpoint on the old Japanese highways, where
> every traveller was inspected before being let through.

## Quick start

Add `.github/workflows/ci.yml` to your repository:

```yaml
name: ci

on:
  push:
    branches: [main]
  pull_request:

permissions:
  contents: read

concurrency:
  group: ci-${{ github.ref }}
  cancel-in-progress: true

jobs:
  sekisho:
    uses: ShyamSundhar1411/sekisho/.github/workflows/ci.yml@b1e2eacea4eef286eb92c0beface7ece876d36c8 # v1.1.0
```

The SHA is the [latest release](https://github.com/ShyamSundhar1411/sekisho/releases)
(Dependabot keeps it current, see below). Then in **Settings > Branches** (or a ruleset) require the check named
**`sekisho / gate`**. That one check passes only when every other check passed
or was skipped, so it never needs updating as sekisho grows.

## Adding your own jobs

Most repositories have checks sekisho cannot know about: end-to-end tests, a
Docker build, a docs build. [`gate.yml`](.github/workflows/gate.yml) folds
them and sekisho into one required check. List every job in its `needs`:

```yaml
jobs:
  sekisho:
    uses: ShyamSundhar1411/sekisho/.github/workflows/ci.yml@b1e2eacea4eef286eb92c0beface7ece876d36c8 # v1.1.0
    permissions:
      contents: read

  e2e:
    runs-on: ubuntu-latest
    permissions:
      contents: read
    steps:
      - uses: actions/checkout@<sha> # v4
        with:
          persist-credentials: false
      - run: make e2e

  checks:
    if: always()
    needs: [sekisho, e2e]
    uses: ShyamSundhar1411/sekisho/.github/workflows/gate.yml@b1e2eacea4eef286eb92c0beface7ece876d36c8 # v1.1.0
    with:
      needs: ${{ toJSON(needs) }}
```

Then require **`checks / gate`** instead of `sekisho / gate`. A new job only
has to join that `needs` list; branch protection never changes again.

| Input | Default | Description |
| --- | --- | --- |
| `needs` | required | Always `${{ toJSON(needs) }}` |
| `allowed-failures` | | Jobs whose failure does not block, such as a flaky or experimental check |
| `must-run` | | Jobs that block when skipped. Other skipped jobs pass, as checks that do not apply are skipped by design. |
| `title` | `gate` | Heading of the results table |
| `runs-on` | `ubuntu-latest` | Runner label |

A name in `allowed-failures` or `must-run` that is not in `needs` fails the
gate, so a typo cannot quietly switch a check off. `gate.yml` also works
without `ci.yml`, over any jobs at all. It arrived in v1.1.0.

## Reading the results

- **Summary.** The gate writes a table of every check, its result and whether
  it blocks to the run's summary page.
- **Annotations.** Findings from gitleaks, osv-scanner, Semgrep, actionlint,
  zizmor, gofmt and ruff are annotated on the lines they concern, in the pull
  request's Files tab. No extra permissions or code scanning are needed.
- **Logs.** Each job prints the tool's full output, and every step in the
  Go, Rust and Python lint jobs runs even after an earlier one fails.

[docs/troubleshooting.md](docs/troubleshooting.md) covers the problems that
come up most often, from `# nosemgrep` placement to scoping a gitleaks
exception.

## Run it locally

The workflow's steps are plain scripts, so the same checks run on your
machine before you push:

```sh
git clone https://github.com/ShyamSundhar1411/sekisho ~/.sekisho
cd your-repository
~/.sekisho/scripts/local.sh                  # every check that applies
~/.sekisho/scripts/local.sh secrets node     # only these groups
```

It needs `git`, `python3` and [uv](https://docs.astral.sh/uv/), plus each
language's toolchain; a language whose toolchain is missing is skipped. Pinned tools are verified against `tools.lock` and
cached in `~/.cache/sekisho`. Semgrep runs in Docker when it is available,
otherwise through uv. Python checks use one interpreter (set
`SEKISHO_PYTHON`), and any `SEKISHO_*` variable the scripts read in CI works
here too, for example `SEKISHO_EXCLUDE=docs`.

## What runs

sekisho looks for each ecosystem's manifest in tracked files and runs the
matching job once per project. Ignored files, `node_modules`, `vendor`,
`testdata` and dot-folders never count. Workspaces and multi-module builds
(uv, Cargo, npm/pnpm/yarn workspaces, Gradle, Maven, .NET solutions, Elixir
umbrellas, pub workspaces, nested CMake) are checked from their root.

| Job | Runs on | What it does |
| --- | --- | --- |
| `hygiene` | every repo | Conflict markers, trailing whitespace, missing final newline, mixed line endings, oversized files, paths that differ only in case, JSON and TOML that do not parse |
| `secrets` | every repo | [gitleaks](https://github.com/gitleaks/gitleaks) over the pushed or pull-request commits (or the whole history) |
| `dependencies` | every repo | [osv-scanner](https://github.com/google/osv-scanner) over every lock file |
| `sast` | every repo | [Semgrep CE](https://github.com/semgrep/semgrep) with the `p/default` ruleset |
| `workflows` | every repo | [actionlint](https://github.com/rhysd/actionlint) (with shellcheck) and [zizmor](https://github.com/zizmorcore/zizmor) over `.github/workflows` |
| `pre-commit` | repos with `.pre-commit-config.yaml` | `pre-commit run --all-files` |
| `python lint` | each Python project | `ruff check` and `ruff format --check` when the repo has no pre-commit config; mypy when the project configures it |
| `python test` | each Python project, per version | Installs with uv and runs pytest on each Python version the project supports |
| `python build` | each Python project | Builds the sdist and wheel, `twine check`, installs the wheel in a clean virtualenv and imports it |
| `go` | each Go module | `gofmt`, `go vet`, golangci-lint, govulncheck, `go test -race`, `go build` |
| `rust` | each Rust crate or workspace | `cargo fmt --check`, `cargo clippy -D warnings`, `cargo test`, `cargo build` |
| `node` | each `package.json` with a lock file (npm, pnpm, yarn, bun) | Installs from the lock file, then the package's `lint`, `format:check`, `typecheck` (or `tsc --noEmit`), `test` and `build` scripts |
| `java` | each Gradle or Maven build (Java, Kotlin) | `gradle build` or `mvn verify`: compile, tests and every check the build configures; Gradle wrapper checksums validated |
| `dotnet` | each solution or project | `dotnet format --verify-no-changes`, `dotnet build`, `dotnet test` |
| `ruby` | each `Gemfile` | `bundle install`, RuboCop or Standard when in the bundle, then RSpec or `rake test` |
| `php` | each `composer.json` | `composer validate` and `install`, `php -l`, PHP-CS-Fixer or PHP_CodeSniffer and PHPStan or Psalm when configured, then the `test` script, Pest or PHPUnit |
| `elixir` | each Mix project or umbrella | `mix format --check-formatted`, `mix compile --warnings-as-errors`, Credo when a dependency, `mix test` |
| `swift` | each Swift package | `swift format lint` when configured, `swift build`, `swift test` |
| `cmake` | each top-level `CMakeLists.txt` (C, C++) | `clang-format` when configured, CMake build, `ctest` |
| `dart` | each Dart or Flutter package | `dart format`, `dart analyze` (or `flutter analyze`), `dart test` (or `flutter test`) |
| `gate` | always | Fails if any job above failed or was cancelled, and tables every result on the run's summary page |

Within each language job every step runs even after an earlier one fails, so
one run reports every problem. A step the project does not use (no `lint`
script, no RuboCop, no `.clang-format`) is skipped with a note, not failed.

### Python details

- **Install.** Projects with a `[project]` table use `uv sync` (with `--locked`
  when `uv.lock` is committed, and `--all-extras` by default). Others, such as
  poetry projects, are installed with `uv pip install -e .` plus any
  `requirements-dev.txt` or `requirements-test.txt`.
- **Versions.** `python-versions` (default 3.11 to 3.14) is filtered by the
  project's `requires-python`, or poetry's `python` constraint.
- **Tests.** pytest runs when the project depends on it. "No tests collected"
  is not a failure.
- **mypy** runs when the project configures it (`[tool.mypy]`, `mypy.ini`,
  `.mypy.ini` or `setup.cfg`). It uses the project's own mypy when it depends on
  one, otherwise sekisho's pinned version against the project's virtualenv.
- **Import check.** Every top-level module in the wheel is imported, or the
  ones listed in `python-import-names`.

### Toolchain versions

Each job reads the version from the project when it pins one, and otherwise
uses the input's default:

| Language | Read from | Default |
| --- | --- | --- |
| Node | `.nvmrc`, `.node-version` | latest LTS |
| Java | `.java-version`, `.sdkmanrc` | 21 (Temurin) |
| .NET | `global.json` | `10.0.x` |
| Ruby | `.ruby-version`, `.tool-versions`, `mise.toml` | latest |
| PHP | `.php-version` | latest |
| Elixir | `.tool-versions` (with `erlang` and `elixir`) | latest |
| Rust | `rust-toolchain.toml` | stable |
| Dart, Flutter | | stable |
| Swift, CMake | the runner's own | |

## Inputs

Every input is optional.

```yaml
jobs:
  sekisho:
    uses: ShyamSundhar1411/sekisho/.github/workflows/ci.yml@b1e2eacea4eef286eb92c0beface7ece876d36c8 # v1.1.0
    with:
      working-directory: services
      exclude: |
        examples
        docs/generated
      python-versions: '["3.12", "3.13"]'
      sast: false
```

| Input | Default | Description |
| --- | --- | --- |
| `working-directory` | `.` | Where to look for projects and what the dependency and SAST scans cover. Hygiene, secrets, workflows and pre-commit always cover the whole repository. |
| `exclude` | | Newline-separated globs, relative to the repository root, that every check skips |
| `runs-on` | `ubuntu-latest` | Runner label for every job |
| `hygiene` | `true` | File hygiene |
| `max-file-size-kb` | `1024` | Largest tracked file allowed. Lock files are exempt. |
| `secret-scan` | `true` | gitleaks |
| `secret-scan-full-history` | `false` | Scan the whole history on every run |
| `dependency-scan` | `true` | osv-scanner |
| `sast` | `true` | Semgrep CE |
| `semgrep-config` | `p/default` | Space-separated Semgrep configs: registry rulesets or paths in your repository |
| `workflow-lint` | `true` | actionlint and zizmor |
| `pre-commit` | `true` | Run `.pre-commit-config.yaml` when present |
| `pre-commit-skip` | | Comma-separated hook ids to skip, for example `no-commit-to-branch` |
| `python` | `true` | All Python jobs |
| `python-versions` | `["3.11", "3.12", "3.13", "3.14"]` | JSON list of versions to test |
| `python-sync-args` | `--all-extras` | Extra `uv sync` arguments |
| `pytest-args` | | Extra pytest arguments |
| `mypy` | `true` | Run mypy where configured |
| `python-build` | `true` | Build, twine check and clean-install import |
| `python-import-names` | | Space-separated modules to import from the wheel |
| `uv-version` | pinned | uv version |
| `go` | `true` | All Go checks |
| `go-version` | `stable` | A Go version, or `go.mod` to use each module's `go` line |
| `golangci-lint` | `true` | golangci-lint |
| `govulncheck` | `true` | govulncheck |
| `go-test-args` | `-race` | Extra `go test` arguments |
| `rust` | `true` | All Rust checks |
| `rust-toolchain` | | Toolchain to use. Empty means the crate's `rust-toolchain.toml`, else `stable`. |
| `cargo-args` | `--all-features` | Extra arguments for clippy, test and build |
| `node` | `true` | JavaScript and TypeScript checks |
| `node-version` | | Node.js version; empty reads `.nvmrc` or `.node-version`, else the latest LTS |
| `java` | `true` | Java and Kotlin checks |
| `java-version` | | JDK version; empty reads `.java-version` or `.sdkmanrc`, else 21 |
| `java-distribution` | `temurin` | JDK distribution |
| `java-args` | | Extra arguments for `gradle build` or `mvn verify` |
| `dotnet` | `true` | .NET checks |
| `dotnet-version` | `10.0.x` | SDK version without a `global.json` |
| `dotnet-format` | `true` | `dotnet format --verify-no-changes` |
| `ruby` | `true` | Ruby checks |
| `ruby-version` | `ruby` (latest) | Version without a version file |
| `php` | `true` | PHP checks |
| `php-version` | `latest` | Version without a `.php-version` |
| `elixir` | `true` | Elixir checks |
| `elixir-version`, `otp-version` | `latest` | Versions without a `.tool-versions` |
| `swift` | `true` | Swift checks |
| `cmake` | `true` | C and C++ checks |
| `cmake-args` | | Extra configure arguments, for example `-DBUILD_TESTING=ON` |
| `dart` | `true` | Dart and Flutter checks |
| `dart-sdk` | `stable` | Dart SDK channel or version |
| `flutter-channel` | `stable` | Flutter channel |

The workflow also outputs one JSON list per language (`python`, `go`, `rust`,
`node`, `java`, `dotnet`, `ruby`, `php`, `elixir`, `swift`, `cmake`, `dart`)
of the projects it found.

`go-version` defaults to `stable` rather than the `go` line in `go.mod`,
because that line is a minimum. Testing on an old patch release would make
govulncheck report every standard library vulnerability fixed since then.

## Skipping files

- **Generated or vendored files**, such as a bundled frontend build, are best
  marked in `.gitattributes`. Hygiene and SAST skip them, and GitHub hides them
  in diffs:

  ```gitattributes
  web/static/** linguist-generated
  third_party/** linguist-vendored
  ```

- **Whole directories** can go in the `exclude` input.
- **Each tool's own config** in your repository is respected:

  | Tool | Config |
  | --- | --- |
  | gitleaks | `.gitleaks.toml`, `.gitleaksignore` |
  | osv-scanner | `osv-scanner.toml` next to the lock file |
  | Semgrep | `.semgrepignore`, `# nosemgrep` comments |
  | zizmor | `zizmor.yml`, `# zizmor: ignore[...]` comments |
  | actionlint | `.github/actionlint.yaml` |
  | golangci-lint | `.golangci.yml` (v2 format) |
  | ruff, mypy | `pyproject.toml`, `ruff.toml`, `mypy.ini` |
  | Rust | `rustfmt.toml`, `clippy.toml`, `rust-toolchain.toml` |
| JavaScript, TypeScript | your `package.json` scripts and their configs (ESLint, Prettier, `tsconfig.json`) |
| Java, Kotlin | your Gradle or Maven build (Spotless, Checkstyle, detekt, ktlint) |
| .NET | `.editorconfig` |
| Ruby | `.rubocop.yml`, `.standard.yml` |
| PHP | `.php-cs-fixer.dist.php`, `phpcs.xml`, `phpstan.neon`, `psalm.xml`, `phpunit.xml` |
| Elixir | `.formatter.exs`, `.credo.exs` |
| Swift | `.swift-format` |
| C, C++ | `.clang-format` |
| Dart | `analysis_options.yaml` |

## Keeping it up to date

Pin sekisho by SHA, as above, and let Dependabot move the pin when a new
release comes out. Add `.github/dependabot.yml` to your repository:

```yaml
version: 2
updates:
  - package-ecosystem: github-actions
    directory: /
    schedule:
      interval: weekly
    cooldown:
      default-days: 7
```

## Publishing to PyPI

PyPI trusted publishing only trusts the top-level workflow that uploads, so it
cannot live inside a reusable workflow. Instead, copy
[`templates/publish-pypi.yml`](templates/publish-pypi.yml) to
`.github/workflows/publish.yml` in the package's repository. Pushing a
`vX.Y.Z` tag then:

1. runs sekisho's checks,
2. builds the sdist and wheel, checks the tag matches the built version and
   runs `twine check --strict`,
3. publishes to PyPI with trusted publishing and attestations, from a `pypi`
   environment,
4. creates a GitHub release with the distributions attached and the notes
   taken from the version's `CHANGELOG.md` section.

The setup steps are at the top of the template.

## How it works

- **Pinned actions.** Every action is pinned to a full commit SHA.
- **Checksummed binaries.** gitleaks, osv-scanner, actionlint, zizmor and
  golangci-lint come from their GitHub releases. [`tools.lock`](tools.lock)
  records each version with its SHA-256, and
  [`scripts/install-tool.sh`](scripts/install-tool.sh) refuses any mismatch.
  govulncheck is installed with `go install`, which verifies it against the Go
  checksum database.
- **Hash-locked Python tools.** ruff, mypy, pre-commit and twine are locked
  with hashes in [`tools/python/uv.lock`](tools/python/uv.lock).
- **Semgrep image.** It is pinned by digest in
  [`tools/semgrep/Dockerfile`](tools/semgrep/Dockerfile).
- **Scripts match the workflow.** Each job checks out sekisho itself at the
  exact commit you pinned, so the scripts and pins always match the workflow
  you are running. The workflow only wires inputs to the scripts in
  [`scripts/checks`](scripts/checks), which is what lets them run locally.
- **Least privilege.** The workflow needs only `contents: read`, never
  persists checkout credentials, and passes every input to scripts through
  environment variables, never by interpolating it into shell code.

## Maintaining sekisho

- Dependabot updates the action pins (including the template's), the Python
  tools, the Semgrep image and the fixture's dependencies. Each update waits
  for a 7-day cooldown.
- Binary tools are updated with `scripts/update_tools.py`, which rewrites
  `tools.lock` from the digests GitHub records for each release asset and
  cross-checks them against the project's own checksums file:

  ```sh
  GH_TOKEN=$(gh auth token) scripts/update_tools.py              # everything to latest
  GH_TOKEN=$(gh auth token) scripts/update_tools.py gitleaks=8.30.1
  ```

- The [self-test](.github/workflows/self-test.yml) runs sekisho against the
  small projects in [`fixtures/`](fixtures), one per ecosystem,, unit-tests the
  scripts and installs every pinned tool. [`tests/negative.sh`](tests/negative.sh)
  then proves each check fails: it plants one defect per throwaway repository
  (a token, a vulnerable pin, unformatted code, a failing test and so on) and
  requires the check to fail and name it.
- Releases: add the version's section to `CHANGELOG.md`, then push a
  `vX.Y.Z` tag. The release workflow creates the GitHub release from that
  section and moves the `vX` tag.

See [CONTRIBUTING.md](CONTRIBUTING.md) to change sekisho, and
[SECURITY.md](SECURITY.md) to report a vulnerability.

## Similar projects

- [alls-green](https://github.com/re-actors/alls-green) is a single action
  for the one-required-check pattern that `gate.yml` also implements. sekisho
  adds the summary table and `must-run`, and needs no third-party action.
- [MegaLinter](https://github.com/oxsecurity/megalinter) and
  [super-linter](https://github.com/super-linter/super-linter) run many
  linters from one container image. sekisho runs fewer tools, adds
  vulnerability, secret and build checks, tests the code on a version matrix,
  and pins each tool by checksum.
- Language-specific reusable workflows check one ecosystem each. sekisho
  finds every project in twelve ecosystems in a repository and checks them
  all behind one gate.

## Licence

[MIT](LICENSE)
