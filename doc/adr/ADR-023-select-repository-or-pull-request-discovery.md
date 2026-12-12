# ADR-023: Select Repository or Pull Request Discovery

Date: 2026-12-12

## Status

Accepted

## Context

ADR-018 establishes separate, text-composable repository discovery and
signing commands.  Repository-first discovery is useful for signing before
a PR is opened, but unattended execution scans repositories and branches
that may have no active review work.  ADR-022 distinguishes blocked signing
from execution failure, but it does not reduce the size of the work queue.

The operator wants to select either discovery unit, operate across multiple
repository owners, and retain one independently provisioned signing identity
per invocation.  PR author selection must not extend signing authority.

## Decision Drivers

- Preserve existing repository-first callers and output.
- Select open pull requests before enumerating any repository branches.
- Sign only the exact same-repository PR head selected for processing.
- Support personal and organization repository owners.
- Keep one signing key and one commit identity per invocation.
- Preserve failure reporting, dry-run semantics, and signing boundaries.

## Decision

Both commands SHALL accept `--discovery-unit repository|pull-request` and
`DISCOVERY_UNIT`, defaulting to `repository`.  Configuration precedence
remains unchanged.  Both commands SHALL support comma-separated `OWNER`
values, trimming, rejecting empty or unsafe elements, and deduplicating
case-insensitively.  An unqualified repository name requires exactly one
owner; legacy fully qualified repository inputs without an owner restriction
remain supported in repository mode.

Repository mode retains the newline-delimited `OWNER/NAME` interface,
branch-pattern discovery, and independent signer verification.  Its existing
repository limit applies per owner.  Pull-request mode requires at least
one owner and exactly one ordinary GitHub account login, supplied through
`PR_AUTHOR` or `--pr-author`.  Repository mode ignores PR_AUTHOR.

The discovery command SHALL query open PRs by that login for each owner
using GitHub search with the appropriate user or organization qualifier.
It SHALL emit `OWNER/NAME#NUMBER` candidate records.  It SHALL paginate and
fail on incomplete results, the search ceiling, or unsuccessful API calls.
One owner's failure does not suppress successful results from other owners,
but the discovery command returns failure overall.  Search is limited to
repositories visible to the configured credentials and GitHub's indexed view.

The signer SHALL validate input records and independently fetch each exact
PR before using its current head.  It SHALL check that the PR is open,
that the author matches, and that both the base and head are in the named,
permitted repository.  Fork-origin PRs with a distinct head repository
are excluded.  The archived and fork repository inclusion settings apply
to the PR's repository; they never authorize cross-repository heads.
The selected branch must satisfy existing branch-pattern constraints.
Duplicate targets are evaluated once.

Before cloning, the signer SHALL compare the selected PR head SHA and
exact branch ref with live Git remote state.  A changed or deleted head
is a safe race skip.  The existing default-branch ancestry, contiguous
single-parent suffix, commit email, signature verification, dry-run, and
exact force-with-lease constraints remain in force.  PR selection is a
snapshot, not an atomic guarantee that the PR remains open during push.

An empty PR candidate stream is a successful no-op.  Failed PR lookups
or malformed metadata remain failures under ADR-022.  The caller MUST
check both discovery and signer exit statuses; upstream discovery failure
takes precedence over a signer's blocked-only status.  Existing repository
mode retains its no-input failure contract.

## Operational Constraints

- A PR author is a routing signal, never cryptographic proof of authorship.
- Each invocation MUST retain exactly one AGENT_NAME, AGENT_EMAIL, and key.
- Different agents MUST use separate invocations and isolated credentials.
- Do not expand a selected PR into a scan of unrelated branches.
- Never follow an API-provided remote URL or cross-repository head.
- Do not use PR state as a substitute for independent commit eligibility.
- Both commands MUST use the same discovery unit and owner configuration.
- No new runtime dependencies, signing credentials, or release artifacts.

## Alternatives Considered

### Replace Repository Discovery Entirely

Rejected because maintenance and pre-PR signing remain legitimate uses.

### Return Only Repository Names From PR Search

Rejected because a matching PR would activate unrelated branches in the
same repository.  Explicit PR records constrain the signer to current heads.

### Accept Multiple PR Authors With One Signing Key

Rejected because discovery would include work from identities that the
configured signer is not authorized to sign.  It would also obscure key
provenance and could encourage relaxing existing email eligibility checks.

### Automatically Select Signing Keys by PR Author

Rejected because PR authorship is not signing authorization.  Multiple
keys in a process would increase credential exposure and introduce an
identity-to-key mapping and policy surface beyond this task.

## Promises

The selected discovery mode limits work selection without expanding
commit rewriting authority.  A successful empty PR search does not trigger
a portfolio scan, and failures remain observable.

## Non-Promises

GitHub search may omit newly created or inaccessible PRs.  A successful
search is not proof of complete organization visibility.  Local email
metadata cannot prove the original commit creator's identity.  RAC does
not establish that the configured private key is registered to the stated
GitHub login; credential provisioning remains the operator's responsibility.
The PR snapshot is not a lock on the PR lifecycle.

## Adversary and Failure Model

Malformed candidate records, mismatched head repositories, untrusted branch
names, failed searches, invalid signatures, and stale remote tips must not
expand mutation authority.  A successful discovery for one owner cannot
hide a failed discovery for another.  The existing threat model and
commit-level constraints remain authoritative.

## Consequences and Compatibility

Repository-first behavior remains the default.  Pull-request mode requires
the existing GitHub CLI on both sides of the pipeline and may perform one
metadata request per candidate.  Scheduled callers using cached discovery
must distinguish the discovery unit, owner list, and PR author; a repository
inventory cannot be interpreted as PR records.  The Jenkins definition
requires a separately verified deployment change.

## Verification

Exercise both modes across generated artifacts, including multiple owners,
invalid lists, single-author validation, empty queues, unsuccessful owner
searches, exact target selection, cross-repository heads, deduplication,
and unchanged commit signing and exit-status boundaries.

## Related Decisions

- ADR-018 remains authoritative for signing, transport, and composition;
  this ADR extends its discovery interface and owner cardinality.
- ADR-022 remains authoritative for outcome classification.  This ADR
  partially supersedes its restriction against PR-state work selection
  only in the explicitly selected pull-request mode.
- ADR-009 and ADR-016 govern verification and threat-model maintenance.
