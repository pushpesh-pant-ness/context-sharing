# ADR-0014: Anyone can create a Project; Project owners manage its members

- **Status:** Accepted
- **Date:** 2026-12-11
- **Proposed change:** [ADR-0019](0019-access-from-entra-groups-and-approved-ai-tools.md) would let owners link Entra groups, and [ADR-0020](0020-content-guard-on-write-soft-purge-retention.md) would let owners restore a purged Entry within 7 days.
- **Builds on:** [ADR-0006](0006-explicit-project-membership.md)

## Context

[ADR-0006](0006-explicit-project-membership.md) made Projects closed by default with explicit members, but didn't say who creates Projects or who manages their members. The options were:
- anyone creates, any member manages
- anyone creates, owners manage
- admins create, owners manage
- self-service joining with approval

## Decision

- **Any signed-in person can create a Project** and becomes its first **Project owner**.
- **Only Project owners** can add or remove members, and make or unmake other owners.
- **A Project always has at least one owner.** The service refuses to remove or demote the last one.
- **No self-service joining for now:** people are added by an owner.
- **Reading, writing and Purge stay open to every member** ([ADR-0006](0006-explicit-project-membership.md), [ADR-0007](0007-secrets-instruction-redaction-purge.md)). Purge isn't limited to owners, because leaks need removing quickly and every Purge is recorded.

## Consequences

- **Creating a Project stays easy,** so ad-hoc work gets shared rather than skipped.
- **No single member can lock others out** or quietly take over a Project.
- **No Project is left without someone in charge.** But if the last owner leaves Ness, their account is disabled and nobody can manage members. This needs an admin override, which isn't designed yet. It should be part of the service owner's duties ([ADR-0013](0013-hosting-central-in-ness-cloud.md)).
- **Owners have to add people by hand,** so new team members wait until an owner acts. Self-service joining could be added later without a redesign.
- **Duplicate Projects are possible,** since anyone can create one, for example two Projects for `billing-service`. Lookup by Project name should warn about close matches, like Work Item creation in [ADR-0009](0009-work-item-service-id-plus-aliases.md).
