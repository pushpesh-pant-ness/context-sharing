# ADR-0005: Versioned updates; Stale updates are rejected and the AI merges

- **Status:** Accepted
- **Date:** 2026-12-11
- **Proposed change:** [ADR-0015](0015-typed-append-only-entries.md) would supersede this ADR: Entries are append-only, so there is no whole-document Version, Stale update or AI merge, except on each person's own Current state.

## Context

Several people can write to the same Work Item's Handoff ([ADR-0004](0004-one-handoff-per-work-item-grouped-by-project.md)). Each writes after every Turn ([ADR-0002](0002-live-handoff-updated-every-turn.md)), and each person's AI rewrites the whole Handoff from its own conversation. Without a rule, the second writer silently erases the first. The options were:
- last writer wins
- versioned updates, where Stale updates are rejected and the AI merges
- one section per author
- claim or lock

## Decision

- Every `update_handoff` includes the **Version it started from**.
- If that isn't the latest Version, the Handoff Service **rejects the update as stale** and returns the latest Version.
- The user's AI **merges** its changes into the latest Version and tries again.
- Every Version is **kept permanently**, with author, time and AI tool.
- The Standing instruction gains a rule: *read the latest Version before updating it, and merge rather than overwrite.*

## Consequences

- **No silent loss:** two people can work on one Work Item at once, and neither erases the other.
- **Merging costs almost nothing:** the AI is already writing the update.
- **Bad merges can be undone:** with full history, a poor merge can be inspected and reverted, and "who did what, with which tool" can be checked.
- **History keeps leaks forever:** with live, unreviewed updates (ADR-0002), anything that leaks into a Version stays in the history. Removing it needs Purge, which is decided in [ADR-0007](0007-secrets-instruction-redaction-purge.md).
- **Merge quality depends on the model,** like Handoff quality in [ADR-0003](0003-neutral-mcp-handoff-service.md). A weak model may drop a teammate's points while merging.
- **A model that ignores the rule** and retries without merging will fail repeatedly instead of overwriting. That's safe, but the Handoff stays out of date until the model merges.
