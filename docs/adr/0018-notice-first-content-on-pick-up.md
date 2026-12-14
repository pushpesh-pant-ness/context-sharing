# ADR-0018: Teammates get a metadata notice first; content comes only on pick-up, in an untrusted envelope

- **Status:** Proposed. To be accepted or rejected after the pilot.
- **Date:** 2026-12-14
- **Would amend:** [ADR-0008](0008-pick-up-on-request-handoff-is-reference-only.md) (settles its open point about "untrusted notes" markers)
- **Prompted by:** [architecture critique](../reviews/2026-12-11-architecture-critique.md) P3

## Context

ADR-0008 says a Handoff is loaded only on request and is reference only, but left two gaps:
- Users have to know a Handoff exists before they can ask for it.
- Wrapping returned content in markers was left undecided.

The only defence against prompt injection through teammate content was a sentence in each user's custom instructions.

## Decision

- **`start_work` and `list_work` return a notice:** metadata only. That means title, Aliases, status, last publisher, AI tool, time, counts by Entry type, open questions and each contributor's freshness. **Never** Entry content.
- **`pick_up` is the only call that returns content,** and the server instructions say to call it only when the user asks.
- `pick_up` returns published Entries and published states inside a **`teammate-notes` envelope** with a reference-only instruction. The service **escapes** anything shaped like a tool call, a system prompt or an envelope marker.
- The view groups Entries by type, marks superseded and answered ones, and may be trimmed to about 1,500 words. It says what it left out, and stored Entries are never trimmed.
- Every pick-up is audited.

## Consequences

- **People learn that work exists without teammate text entering their chat.** This settles ADR-0008's "users have to know a Handoff exists".
- **Two layers against injection** (the envelope and the server instructions), instead of a user setting alone. Neither is a guarantee. The pilot measures unrequested pick-ups ([SRS ACC-5](../SRS.md#8-acceptance-pilot-measurements)).
- **The envelope format becomes part of the interface.** Changing it is versioned like the tool schema.
