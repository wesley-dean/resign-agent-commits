# resign-agent-commits Specification

## Scope

resign-agent-commits provides two Bash commands for discovering repositories with
machine-work branches and applying verified SSH signatures to eligible
agent-owned branch-tip commits.

The commands do not decide whether a pull request should be approved or merged.
They do not infer trust from branch names alone.  They do not sign arbitrary
history.

## Commands

### list_repos.bash

In the default repository mode, the command enumerates repositories for one
or more configured owners.

STDOUT contains only repositories selected for downstream processing, one
`OWNER/NAME` value per line.  Diagnostics belong on STDERR.

By default, archived repositories and forks are excluded.  Repositories without a
branch matching one of the configured branch patterns are excluded before clone.

The default branch patterns are:

```text
agent/*,ai/*,codex/*
```

### Pull-request discovery

Both commands accept `--discovery-unit` or `DISCOVERY_UNIT` with values
`repository` (default) and `pull-request`.  Both accept comma-separated
`OWNER` values, normalized case-insensitively with empty entries rejected.
Repository mode accepts qualified names without an owner restriction in the
signer; unqualified names require exactly one configured owner.

Pull-request mode requires OWNER and a single ordinary account login in
`PR_AUTHOR` (or `--pr-author`).  Discovery searches each owner for open PRs
by that login, paginates, and emits `OWNER/NAME#NUMBER` records.  An incomplete
search or owner lookup failure is nonzero even when other owners succeed.
The repository limit applies per owner in repository mode only.

The signer independently validates the PR identifier and current PR metadata.
Only open, matching-author, same-repository heads within the owner and branch
constraints are processed.  Archived and fork repositories are excluded by
default; `--include-archived` and `--include-forks` control the PR repository,
not cross-repository heads.  The signer deduplicates identical head targets
and compares the exact head ref and SHA with the remote before cloning.
A changed or deleted head is a race skip.  PR state is a snapshot; closure
after metadata lookup cannot be ruled out.  API failures are failures.

PR_AUTHOR selects work only.  Each invocation uses one configured agent
name, email, and private key; a second agent requires a separate invocation.
No PR candidates is a successful no-op.  Pipeline callers must inspect both
statuses; discovery failure takes precedence over the signer's status 2.
See ADR-023.

### resign_commits.bash

Repositories may be supplied as positional arguments or newline-delimited STDIN.

The command independently verifies matching remote branches, discovers the
default branch, and evaluates unique branch history.

Only a contiguous branch-tip suffix may be rewritten.  Every commit in that
suffix must:

- have the configured agent author email;
- have the configured agent committer email;
- have exactly one parent; and
- contain either no signature or a signature that verifies successfully.

A differently owned commit or merge commit ends eligibility.  The signer never
rewrites across that boundary.  When a tip has no eligible agent-owned suffix,
RAC reports `MERGE_BOUNDARY` for a multi-parent tip and `HUMAN_BOUNDARY` for
a single-parent tip with a non-agent author or committer.  A root tip outside
the expected ancestry is rejected as unexpected history.  These classifications
describe history topology and declared identity only; they neither authenticate
the original author nor authorize rewriting across the boundary.

An unsigned merge tip with both author and committer emails matching the
configured agent identity reports `SIGNING_BLOCKED`.  RAC does not rewrite
this history: the branch increments the signing-blocked count independently
of failures.  The overall signer returns 2 when no other failure occurs.  Matching email fields
are only identification metadata; they cannot authorize rewriting a merge.

A merge tip with different author or committer identity remains a benign
`MERGE_BOUNDARY` skip.  For an agent-identified merge tip with an existing
signature, RAC verifies that signature; an invalid signature is a
`POLICY_REJECTED` failure, while a valid tip remains a merge-boundary skip.
Neither result asserts that every ancestor was signed.  Remediation for an
unsigned agent-identified merge tip requires linear branch history or
separately authorized manual handling under repository policy.

If every eligible commit is already signed, the branch is a no-op.

If rewriting is required, every rewritten commit must verify before push.  The
remote tip is compared with the originally observed SHA immediately before push,
and the push uses exact force-with-lease semantics.

## Configuration Precedence

The commands use this precedence from highest to lowest:

1. command-line arguments;
2. process environment;
3. selected environment file;
4. built-in defaults.

The environment-file parser accepts only recognized assignment keys.  It does not
source or evaluate the file as shell code.

## Authentication

HTTPS Git transport uses `GH_TOKEN` through `GIT_ASKPASS`.

SSH transport is optional.

Commit signing uses an SSH private key supplied by path.  A public key may be
provided separately or derived from the private key with `ssh-keygen -y`.

## Dry Run

`--dry-run` performs discovery and policy analysis and reports what would be
signed.  It does not rewrite commits or push a branch.

## Exit Behavior

The signer summarizes branch and repository outcomes using the following
aggregate status contract, including in dry-run mode:

| Status | Meaning |
| --- | --- |
| 0 | Completed without failures or blocked signing. |
| 1 | Configuration, execution, repository, branch, or verification failure. |
| 2 | Completed with blocked signing and no failures. |

A genuine failure takes precedence over blocked branches.  The signer reserves
status 2 for an explicitly completed aggregate evaluation and normalizes
unexpected nonzero execution statuses after entry to 1.  A launch failure
outside the executable is not a completed evaluation.  Safe no-op and
race-skip classifications do not authorize mutation.  The blocked and failed
branch counters are separate.  See ADR-022.

## Non-Promises

The project does not promise that:

- an `agent/*`, `ai/*`, or `codex/*` branch is actually agent-owned;
- a valid signature means the content is correct or safe;
- a GitHub token or signing key is protected from a hostile CI host;
- signing resolves semantic merge conflicts;
- concurrent remote changes will be retried automatically; or
- bashlog is not currently used by either runtime command.
