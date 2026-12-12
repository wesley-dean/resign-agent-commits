# ADR-022: Distinguish Blocked Signing from Execution Failure

Date: 2026-12-12

## Status

Accepted

## Context

ADR-018 restricts signing to a contiguous agent-identified single-parent
suffix.  ADR-019 makes unsigned agent-identified merge tips visible as
`SIGNING_BLOCKED` and requires a nonzero aggregate result.  Its intent
remains valid: an unsigned merge must not be rewritten or treated as signed.

In unattended portfolio-wide Jenkins runs, one such branch can repeatedly
produce the same failure result even when RAC evaluates the rest of the
portfolio successfully.  The operator reported consecutive failed runs after
a signing-blocked branch was encountered.  Treating an unresolved history
boundary and an execution or verification error as indistinguishable failures
reduces the usefulness of operational alerts.  A closed pull request is not
sufficient evidence that its branch should be ignored or deleted.

## Decision Drivers

- Retain nonzero reporting of incomplete signing.
- Preserve existing mutation and signature-verification restrictions.
- Distinguish completed scans with blocked work from failed execution.
- Give actual failures precedence in mixed batches.
- Keep branch selection independent of pull request lifecycle.

## Decision

The signer SHALL expose the following aggregate exit-status contract:

| Status | Meaning |
| --- | --- |
| 0 | Evaluation completed without failures or signing-blocked branches. |
| 1 | Execution, configuration, repository, branch, or verification failure. |
| 2 | Evaluation completed with signing-blocked branches and no failures. |

`SIGNING_BLOCKED` SHALL increment its own counter without incrementing
the failed-branch counter.  `POLICY_REJECTED`, including an invalid existing
signature, remains a failure.  Ordinary human, merge, no-op, and race skips
retain their previous meanings.  A failed branch or repository takes
precedence over any number of blocked branches.

Status 2 SHALL be reserved for a completed aggregate evaluation.  A
subordinate command or shell error that returns 2 MUST NOT be misreported
as blocked signing.  The executable normalizes unsuccessful execution after
entry to 1 unless the aggregate result explicitly permits 2.  Failure to
clean up temporary signer state also remains a failure.  Launch failures
outside the executable's control are failures, not completed evaluations.

The signer SHALL retain the warning, blocked count, and manual-remediation
guidance.  Dry-run SHALL use the same outcome distinctions without mutating
history.

This decision partially supersedes ADR-019 only in its failed-branch
aggregation and numeric exit status.  Its classification, nonzero completion
requirement, and prohibition on rewriting merges remain in force.  ADR-018's
signing authority and race protections are unchanged.

## Operational Constraints

- No merge or human-owned commit may be rewritten or signed under this change.
- A blocked scan MUST NOT return success or assert complete signing.
- Genuine failures, including invalid signatures, MUST take precedence.
- A failed Git object read MUST NOT be classified as an unsigned merge.
- The command MUST NOT depend on PR state to select branches.
- Callers MUST distinguish the signer's exit status from other commands in
  a pipeline and treat unexpected statuses as failures.

## Alternatives Considered

### Return Success for Signing-Blocked Branches

Rejected because incomplete signing would be indistinguishable from a
successful no-op, recreating the misleading outcome identified in ADR-019.

### Treat All Nonzero Results as Jenkins Failure

Rejected as the only reporting option because persistent intentional refusals
obscure newly occurring operational errors.  Strict callers remain free to
treat every nonzero exit as failure.

### Select Only Branches With Open Pull Requests

Rejected because useful branches can exist independently of pull requests.
PR lifecycle is not a signing authorization signal.

### Sign Merge Commits Automatically

Rejected because it expands signing and mutation authority beyond ADR-018.
No new signing mode or override is authorized.

## Adversary and Failure Model

An actor can spoof agent email metadata and create an unsigned merge tip.
This can still cause a nonzero result requiring investigation; it does not
grant signing authority.  A malformed or unverified signature remains a
hard failure.  Status 2 does not attest ancestor signatures or establish
compliance with GitHub branch protection.

Consumers must not convert unrelated command errors into an unstable result.
A scheduled Jenkins job may map the revised signer's status 2 to
`UNSTABLE`, status 0 to `SUCCESS`, and all other statuses to `FAILURE`.
It must not apply that mapping to bootstrap, inventory, or credential-check
failures.  Consumers of older releases must retain the older contract until
the revised artifact is deployed.

## Compatibility and Migration

The numeric exit-status contract changes: blocked-only runs previously
returned 1 and now return 2.  This is a breaking interface change under
ADR-011.  Consumers rejecting every nonzero status remain fail-closed;
consumers interpreting individual numeric values must migrate.
The Jenkins job definition requires a separate deployment step after a
validated release.  Cached artifacts must be refreshed before observing
the new behavior.

## Verification and Expected Outcomes

Tests SHALL demonstrate exact statuses 0, 1, and 2, precedence of failures
over blocked branches, nonmutation of blocked history, and rejection of a
subordinate failure returning 2.  Exercise the public executable and the
established artifact matrix.  Separately verify that Jenkins classifies a
blocked-only run as unstable and a genuine failure as failed.

## Consequences

Operators can distinguish unresolved boundaries from failed execution
without deleting branches or weakening signing policy.  Strict consumers
continue to receive nonzero incomplete-signing results.  Updating the
executable alone does not change Jenkins' treatment of nonzero statuses.

## Relationships to Prior Decisions

- ADR-018 governs signing boundaries and push safety.
- ADR-019 remains authoritative except for aggregate failure accounting
  and numeric status, which this ADR refines.
- ADR-009 governs artifact behavior tests.
- ADR-011 governs the breaking-change release classification.
- ADR-016 governs threat-model maintenance for this reporting boundary.
