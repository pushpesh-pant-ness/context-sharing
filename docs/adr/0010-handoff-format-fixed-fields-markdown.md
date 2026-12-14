# ADR-0010: A Handoff is a set of fixed fields, each holding short Markdown

- **Status:** Accepted
- **Date:** 2026-12-11
- **Proposed change:** [ADR-0015](0015-typed-append-only-entries.md) would turn the fixed fields into typed Entries (Goal and Done become `done`/`note`, Decisions `decision`, Dead ends `dead_end`, Open questions `question`, Artifact links `links`), keep Current state and Next steps per person, and apply the 1,500-word limit to the pick-up view instead of stored content.

## Context

The Handoff's format affects several earlier decisions:
- the service checking required sections ([ADR-0003](0003-neutral-mcp-handoff-service.md))
- AI merges ([ADR-0005](0005-versioned-updates-reject-stale-ai-merges.md))
- Redaction ([ADR-0007](0007-secrets-instruction-redaction-purge.md))
- checking claims against Artifacts ([ADR-0008](0008-pick-up-on-request-handoff-is-reference-only.md))
- the cost of rewriting it after every Turn ([ADR-0002](0002-live-handoff-updated-every-turn.md))

The options were free Markdown with required headings, fully structured JSON, or a mix.

## Decision

`update_handoff` takes these **fixed fields**:

| Field | Type | Required |
|---|---|---|
| Goal | short Markdown | yes |
| Done | short Markdown | yes |
| Decisions (what and why) | short Markdown | yes |
| Dead ends (what and why) | short Markdown | yes, may be "none" |
| Current state | short Markdown | yes |
| Next steps / open questions | short Markdown | yes |
| Artifact links | list of `{label, url}` | yes, may be empty |

- The service **rejects** an update that is missing a required field or has a malformed Artifact link.
- **Size limit: about 1,500 words in total.** An update over the limit is rejected, and the AI must condense it, for example by trimming items that are Done. Full detail stays in the Version history. *The number was taken as a default; adjust it once there's real use to go on.*
- The service turns a Handoff into readable Markdown for people.

## Consequences

- **The required-field check is reliable:** MCP tools take structured input, so a missing field is a clear error, not a guess about headings.
- **Room for nuance:** Markdown inside each field avoids the weight of full JSON.
- **Artifact links can be checked:** the service can verify that they're real links, and a reader's AI can follow them to check claims.
- **The Handoff stays distilled:** without a limit, rewriting after every Turn would grow it into the transcript ruled out in [ADR-0001](0001-share-handoffs-not-transcripts.md).
- **Merges happen field by field,** which makes it easier for the AI to keep a teammate's points.
- **Trimming loses detail from the latest Version.** Older detail can be recovered only by reading earlier Versions, which takes deliberate effort.
- **Changing the fields later is a breaking change** for every user's Standing instruction and every MCP client, so it must be versioned.
