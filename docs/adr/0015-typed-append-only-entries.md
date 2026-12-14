# ADR-0015: A Handoff is a log of typed, append-only Entries plus a Current state per person

- **Status:** Proposed. To be accepted or rejected after the pilot ([SRS §8](../SRS.md#8-acceptance-pilot-measurements)).
- **Date:** 2026-12-14
- **Would supersede:** [ADR-0005](0005-versioned-updates-reject-stale-ai-merges.md) and the "rewrite after every Turn" part of [ADR-0002](0002-live-handoff-updated-every-turn.md)
- **Would amend:** [ADR-0010](0010-handoff-format-fixed-fields-markdown.md) (the fixed fields become Entry types)
- **Prompted by:** [architecture critique](../reviews/2026-12-11-architecture-critique.md) P1, P2, P3, P7

## Context

Under ADR-0002 and ADR-0005, each person's AI rewrites the whole Handoff (about 2,000 tokens) after every Turn, after first reading the latest Version, and merges any teammate's changes itself. The critique found four problems with this:
- it costs latency and context (P1)
- repeated rewriting wears away Decisions and Dead ends (P2)
- read-before-write loads teammates' text automatically (P3)
- AI merges can drop content and credit it to the wrong person (P7)

## Decision

- A Work Item's shared context is a **log of Entries**. Each Entry is one `decision`, `dead_end`, `done`, `question`, `answer`, `note` or `link`, with typed fields of short Markdown (about 120 words at most) and pinned Artifact links.
- **Entries are append-only.** Nobody edits one. A correction is a new Entry that `supersedes` the old one. An answer is a new Entry that points at its question.
- Each Entry records its own **author, AI tool, session and time**, set by the service from the token and session.
- Each contributor has their own **Current state** and **Next steps** per Work Item. These are the only rewritable content. A Stale update can happen only against your own state.
- The readable Handoff is a **view** built on read (see [ADR-0018](0018-notice-first-content-on-pick-up.md)). The roughly 1,500-word limit applies to that view, not to what is stored.
- The database enforces append-only itself ([database §3](../database.md#3-entry-lifecycle)).

## Consequences

- **Writes are small:** a Turn sends only what it produced, often nothing.
- **No AI merge and no retry loop:** two people writing at once just add Entries side by side.
- **Decisions and Dead ends keep their original wording forever.** This is the information that matters most when someone picks the work up.
- **Provenance survives hand-offs,** because it's per Entry, not per Version.
- **The writer never needs to read teammates' content,** which closes the automatic-loading path in P3.
- **Readers see a list, not a narrative.** The Summary view, or the reader's AI, has to turn it into a story, and the view can be trimmed.
- **More rows than one document per Work Item.** That's cheap at the expected volume ([database §6](../database.md#6-sizing-rough-to-be-measured-in-the-pilot)).
- **Changing Entry types is a breaking change,** as field changes were under ADR-0010. The tool schema is versioned.
