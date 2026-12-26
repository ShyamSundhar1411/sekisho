# Security policy

sekisho runs inside other projects' CI, so a flaw in it can reach every
repository that calls it. Please report vulnerabilities privately.

## Reporting

Use [private vulnerability reporting](https://github.com/ShyamSundhar1411/sekisho/security/advisories/new)
(the **Report a vulnerability** button on the Security tab). Please do not
open a public issue or pull request for a vulnerability.

Include what an attacker could do, the affected workflow, script or input,
and the steps or a workflow that reproduces it. You can expect an
acknowledgement within a week. Once a fix is released, the advisory is
published with credit to you, unless you would rather stay anonymous.

## Supported versions

Fixes go into the latest release. Callers pin sekisho by commit, so a fix
reaches a repository when it moves its pin, which Dependabot proposes
automatically.

## In scope

- Script or command injection through inputs, file names or repository
  content
- A pinned tool, image or action that can be swapped without a checksum or
  digest mismatch
- A token or credential exposed, persisted or granted more permission than a
  job needs
- A check that silently passes when it should fail

Findings in the tools sekisho runs (gitleaks, Semgrep and so on) belong with
their projects, unless the way sekisho uses them causes the problem.
