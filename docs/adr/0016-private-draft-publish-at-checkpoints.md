# ADR-0016: Entries stay in a private draft and are published at checkpoints

- **Status:** Proposed. To be accepted or rejected after the pilot.
- **Date:** 2026-12-14
- **Would supersede:** the "visible to the team immediately" part of [ADR-0002](0002-live-handoff-updated-every-turn.md)
- **Prompted by:** [architecture critique](../reviews/2026-12-11-architecture-critique.md) P4, P6

## Context

ADR-0002 publishes every update the moment it's written, with no chance to catch a mistake. The critique showed two problems:
- Pattern-based Redaction can't catch the leaks that matter most to Ness: client names, commercial terms and remarks about people (P4).
- "Every Turn" can't be achieved in several target tools, so a Handoff can look live when it isn't (P6).

## Decision

- New Entries, and changes to a person's Current state, are a **private draft** that only the author can see.
- A **checkpoint** publishes the author's drafts on that Work Item. Checkpoints are:
  - git `post-commit` or `pre-push` (hook client)
  - Claude Code `Stop` or `SessionEnd` (hook client)
  - an explicit "hand this off" from the user
  - **auto-publish** after a Project-set idle time (default 2 hours)
- The author can **discard** drafts at any time. Drafts never published are deleted after 7 days.
- A Project can set **review required**. Then hooks and the timer don't publish. The user sees the drafts at their next interactive call and chooses to publish, edit (by superseding) or discard.
- Each published Entry records its **publish trigger**.

## Consequences

- **A window to catch mistakes,** without anyone needing to remember to share.
- **Freshness depends on checkpoints.** With hooks, sharing happens at every commit or session end. Without them, it happens at hand-off or within 2 hours. Notices show each contributor's freshness, so a stale Handoff looks stale.
- **Client Projects can require review,** at the cost of some freshness and a little effort.
- **Hooks are recommended, not required.** The timer covers tools that have no hooks.
- **Drafts are stored in the database** (redacted on the way in, see [ADR-0020](0020-content-guard-on-write-soft-purge-retention.md)), so they appear in backups until they expire.
