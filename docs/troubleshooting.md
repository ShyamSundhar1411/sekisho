# Troubleshooting

Problems that come up when adopting sekisho, and how to fix each one. Run
[`scripts/local.sh`](../README.md#run-it-locally) to try a fix before pushing.

## The gate

### The required check never reports ("Expected — Waiting for status")

The check is named `<your job id> / gate`. With the quick start's job id
`sekisho` it is `sekisho / gate`; rename the job and the check name changes
with it. Look at the names on a recent run and require that one. If you
combine jobs with `gate.yml`, require `<that job id> / gate` instead.

### A job I added is not covered by the gate

The gate only sees the jobs in its `needs` list. List every job there, or call
[`gate.yml`](../README.md#adding-your-own-jobs) with `needs: ${{ toJSON(needs) }}`
so the table on the run's summary page shows exactly what was checked.

### A check was skipped and the gate still passed

That is deliberate: checks that do not apply (no Go code, no pre-commit
config) are skipped. To fail when one of your own jobs is skipped, list it in
`gate.yml`'s `must-run` input.

## Semgrep (`sast`)

### `# nosemgrep` does not silence a finding

- Put the comment on the line directly above the flagged line, or at the end
  of it.
- Give the full rule id, exactly as the finding prints it:
  `# nosemgrep: python.lang.security.audit.subprocess-shell-true.subprocess-shell-true`.
- Write nothing after the id. `# nosemgrep: <id> -- reason` is not
  recognised; put the reason on a comment line of its own.
- Formatters such as black move long trailing comments onto the next line,
  away from the code. Use the line above.

### Skipping files or whole rules

List paths in `.semgrepignore`, or mark generated and vendored files in
`.gitattributes` (`linguist-generated` / `linguist-vendored`), which every
check skips. To change the rules, set the `semgrep-config` input, for example
`p/default p/python` or a rules file in your repository.

## zizmor (`workflows`)

### It fails on a finding marked informational

zizmor exits non-zero for any finding at the persona sekisho uses, whatever
its severity. Fix the finding, or ignore it explicitly.

### `# zizmor: ignore[rule]` has no effect

The comment must be a YAML comment, so it cannot go inside a `run: |` block:
there it is shell text. Either put it on a line zizmor reports that is plain
YAML (`uses:` lines, a one-line `run:`), or ignore the location in
`.github/zizmor.yml`:

```yaml
rules:
  template-injection:
    ignore:
      - release.yml:42
```

### `unpinned-uses`, `artipacked` and `excessive-permissions`

Pin each action to a full commit SHA with the version as a comment
(`uses: actions/checkout@<sha> # v4.2.2`), set `persist-credentials: false`
on `actions/checkout`, and give each job only the `permissions` it needs, with
`permissions: {}` at the top of the workflow. Dependabot's `github-actions`
ecosystem keeps the SHAs current.

## gitleaks (`secrets`)

### A false positive in a bundled or test file

Scope the exception as narrowly as you can: one rule, one path. In
`.gitleaks.toml` at the repository root:

```toml
[extend]
useDefault = true

[[allowlists]]
description = "Minified third-party bundle"
targetRules = ["generic-api-key"]
paths = ['''^web/static/vendor/''']
```

A single known finding can instead be listed by fingerprint in
`.gitleaksignore`; gitleaks prints the fingerprint with each finding.

### A real secret was committed

Revoke it first: once pushed, treat it as public, even after rewriting
history. Then remove it from the code and load it from the environment or a
secret store.

## osv-scanner (`dependencies`)

### A vulnerable dependency

Update only that package, within your version constraints:

| Tool | Command |
| --- | --- |
| uv | `uv lock --upgrade-package <name>` |
| poetry | `poetry update <name> --lock` |
| pip-tools | `pip-compile --upgrade-package <name>` |
| Cargo | `cargo update -p <name>` |
| Go | `go get <module>@<fixed version> && go mod tidy` |
| npm | `npm update <name>` |

If no fix exists yet, or the vulnerable code is unreachable, record the
exception with a reason and an expiry in `osv-scanner.toml` next to the lock
file:

```toml
[[IgnoredVulns]]
id = "GHSA-xxxx-xxxx-xxxx"
ignoreUntil = 2027-03-01
reason = "Only the CLI uses this package, never on untrusted input."
```

### `requirements.txt` and the lock file disagree

When a pre-commit hook such as `poetry-export` generates `requirements.txt`,
the hook fails if the committed file has drifted. Run the hook and commit the
result: `pre-commit run poetry-export --all-files`.

## Python

### ruff did not run

When the repository has a `.pre-commit-config.yaml`, sekisho runs that
instead of its own ruff, so your hooks and their versions decide. Without
one, `ruff check` and `ruff format --check` run with your `pyproject.toml`
settings.

### mypy did not run, or runs too strictly

mypy runs only when the project configures it (`[tool.mypy]`, `mypy.ini`,
`.mypy.ini` or `setup.cfg`), with exactly that configuration. Turn it off
with the `mypy: false` input.

### The clean-virtualenv import fails

The wheel is installed alone, without your development dependencies, and
each top-level module is imported. A failure usually means a runtime
dependency is missing from `[project.dependencies]`, or a module imports
something only present in the source tree. To import only some modules, set
`python-import-names`.

## Go

### govulncheck reports standard library vulnerabilities

sekisho builds with the latest stable Go (`go-version: stable`), not the
minimum in `go.mod`, because an old toolchain carries every standard library
vulnerability fixed since. If you set `go-version: go.mod`, raise the `go`
line, or add a `toolchain` line.

### golangci-lint finds issues locally but not in CI, or the reverse

sekisho uses golangci-lint v2 and your `.golangci.yml`. A v1 config is
rejected; run `golangci-lint migrate` to convert it.

## Rust

### clippy started failing without a code change

A new stable Rust brings new lints, and `-D warnings` turns them into
errors. Fix them, or pin the toolchain in `rust-toolchain.toml` and update it
on your own schedule.

## JavaScript and TypeScript

### A step was skipped

sekisho runs the package's own scripts: `lint`, `format:check` (or
`check-format`, `prettier:check`), `typecheck` (or `type-check`, `tsc`),
`test` and `build`. Add the script and the step runs; leave it out and the
step is skipped. Without a `typecheck` script, a package with a
`tsconfig.json` and TypeScript installed gets `tsc --noEmit`.

### The install fails with a lock file error

`npm ci`, `pnpm install --frozen-lockfile`, `yarn install --immutable` and
`bun install --frozen-lockfile` refuse a lock file that does not match
`package.json`. Run the install locally and commit the updated lock file.
pnpm and yarn run at the version in `packageManager`, through corepack.

### Tests hang

sekisho sets `CI=true`, which stops Jest and Vitest from watching. A runner
that still waits for input needs its own non-interactive flag in the `test`
script.

## Java and Kotlin

### The build needs a different JDK

Add a `.java-version` file, or set the `java-version` input. Gradle builds
with a toolchain block download that JDK themselves only when a toolchain
resolver plugin is configured.

### Gradle wrapper validation failed

`gradle-wrapper.jar` does not match any official Gradle release. Regenerate
it with `gradle wrapper`, and treat an unexpected mismatch as a possible
supply-chain attack.

## .NET

### `dotnet format` fails on code nobody changed

Without an `.editorconfig`, dotnet format applies the default .NET
conventions. Run `dotnet format` once and commit the result, add an
`.editorconfig` with your conventions, or set `dotnet-format: false`.

### MSB1011: more than one project or solution file

sekisho builds the folder's only solution, or its only project. With several,
keep one solution at the root that includes the others.

## Projects that need services or system packages

Rails tests that need PostgreSQL, PHP code that needs an extension, C++ that
links against a system library, and Apple-only Swift frameworks cannot be
set up generically. Turn that language's job off (`ruby: false`,
`cmake: false` and so on) and run it as your own job, with `services:` or
`apt-get install`, next to sekisho through
[`gate.yml`](../README.md#adding-your-own-jobs). It still counts toward the
one required check.

## pre-commit

### A hook fails only in CI

Hooks such as `no-commit-to-branch` make sense on a laptop but not in CI.
Skip them with the `pre-commit-skip` input: `pre-commit-skip: no-commit-to-branch`.
