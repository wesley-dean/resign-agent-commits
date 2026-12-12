# resign-agent-commits

resign-agent-commits provides two Bash commands for discovering machine-work
branches across GitHub repositories and applying verified SSH commit signatures
to the eligible agent-owned suffix of those branches.

## Commands

`list_repos.bash` enumerates repositories for one or more owners and, by default, writes only
repositories that expose at least one configured matching branch.  The default
patterns are `agent/*,ai/*,codex/*`.

`resign_commits.bash` independently rechecks matching branches and rewrites only
the contiguous single-parent branch-tip suffix whose author and committer email
match the configured agent identity.  Human-owned and merge commits are hard
boundaries.  Existing invalid signatures are rejected, remote state is rechecked
before push, and updates use exact force-with-lease semantics.

A multi-parent branch tip reports `MERGE_BOUNDARY` instead of being mistaken for
a human-owned commit.  If the tip is unsigned and both its author and committer
emails match the configured agent, RAC reports `SIGNING_BLOCKED` and the run
finishes with status 2 if no actual failures occur.  This requires operator
remediation; RAC does not sign or rewrite merge commits.  A signed merge tip with agent-matching email
metadata must verify before it can remain a benign skip.  Matching emails alone
do not authenticate the creator, and safe skip results do not audit ancestors.
See ADR-019 and ADR-022 for the signing policy and aggregate exit contract.

The signer returns 0 for a successful evaluation, 1 for execution or
verification failures, and 2 for a completed evaluation with blocked signing
but no failures.  Status 2 is still nonzero; it does not authorize merging.
Scheduled Jenkins jobs may map that result to `UNSTABLE` after deploying the
revised artifact.  Other failures take precedence and must remain failures.

The normal composition is:

```bash
src/list_repos.bash |
  src/resign_commits.bash
```

Dry-run mode performs discovery and policy evaluation without rewriting or
pushing:

```bash
src/list_repos.bash |
  src/resign_commits.bash --dry-run
```

Both commands accept `DISCOVERY_UNIT=repository|pull-request` (default:
`repository`) and comma-separated `OWNER` values.  Pull-request discovery
selects open PRs by one `PR_AUTHOR` account.  Discovery emits exact
`OWNER/NAME#NUMBER` records; the signer independently checks the current
PR and processes only its matching same-repository head branch.

For scheduled work, configure both commands consistently, for example:

```bash
export DISCOVERY_UNIT=pull-request
export OWNER=wesley-dean,kdaweb
export PR_AUTHOR=wesley-dean-agent
src/list_repos.bash | src/resign_commits.bash
```

Provision one matching commit identity and signing key per invocation.
Use a separate invocation for another signing identity.  Inspect both
pipeline exit statuses: discovery failure takes precedence over signer
status 2.  An empty PR queue is a successful no-op.

See [the specification](doc/resign-agent-commits-spec.md) and
[threat model](doc/threat-model.md).

## Dependencies

GNU Make is the canonical orchestration surface.  The Makefile bootstraps only
the pinned released `bashdeps` executable and verifies its SHA-256 digest.
`bashdeps` then synchronizes `dependencies.txt`.

The manifest currently pins released bash-doxygen, Bash-Minifier, bashlog, and
adrctl artifacts.  Downloaded dependencies live under `vendor/` and are not
committed.  bashlog is intentionally downloaded now but is not yet used by either
runtime command; that migration is separate backlog work.

```bash
make deps
make deps-check
```

## Build and Release Files

`make build` injects version, build date, and build commit provenance and creates
three flavors of each command plus SHA-256 companions:

```text
dist/list_repos.dev.bash
dist/list_repos.dev.bash.sha256
dist/list_repos.bash
dist/list_repos.bash.sha256
dist/list_repos.min.bash
dist/list_repos.min.bash.sha256
dist/resign_commits.dev.bash
dist/resign_commits.dev.bash.sha256
dist/resign_commits.bash
dist/resign_commits.bash.sha256
dist/resign_commits.min.bash
dist/resign_commits.min.bash.sha256
```

Releases therefore contain twelve files.

## Testing

Bats exercises all six executables.  Unit tests cover maintained functions,
temporary local Git repositories provide integration-style history tests, and
pull-request CI performs a read-only live GitHub smoke test with `gh` and
`resign_commits.bash --dry-run`.

```bash
make test
make test-report
```

## Documentation

Maintained Bash follows
[the adopted Bash documentation standard](doc/standards/bash/documentation-standard.md).

`make docs` generates Doxygen HTML under `doc/reference/`.  The Pages workflow
publishes that generated directory; it is not committed.

The exact coding-standards release is recorded in [`.codingstandardrc`](.codingstandardrc)
and materialized under `doc/standards/`.

## Dependency Maintenance

Routine GitHub Actions version updates are managed through the central
Jenkins Renovate service, with explicit root `renovate.json` enrollment.
Scheduled Dependabot version-update proposals are disabled by setting
`open-pull-requests-limit: 0` while Dependabot security updates and
vulnerability alerts remain separate. Existing `dependabot[bot]`-scoped
non-major auto-merge behavior is retained for security PRs, without
bypassing human code-owner approval or required CI for Renovate.

Existing routine Dependabot PRs are retired with a migration reference.
A merged configuration is not proof of a successful future Jenkins run.
See [ADR-021](doc/adr/ADR-021-migrate-routine-dependency-updates-to-renovate.md).

## License

This project is dedicated to the public domain under CC0 1.0 Universal.
