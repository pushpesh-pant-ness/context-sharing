# ADR-0002: The Handoff is live, updated after every Turn and visible straight away

- **Status:** Accepted
- **Date:** 2026-12-11
- **Proposed change:** [ADR-0015](0015-typed-append-only-entries.md) would replace the whole-document rewrite after every Turn with small append-only Entries, and [ADR-0016](0016-private-draft-publish-at-checkpoints.md) would replace immediate publishing with private drafts published at checkpoints.
- **Amends:** the "less leakage" consequence of [ADR-0001](0001-share-handoffs-not-transcripts.md)

## Context

ADR-0001 made the Handoff the unit that gets shared, but left open who writes it and when. The options were:

1. The person writes it by hand when they stop
2. Their AI writes it on request, and they review it
3. Their AI writes it automatically
4. It's required at checkpoints (PR, reassignment, end of day)

If it's automatic, there's a second choice: is each update published straight away, or kept in a private draft and published later (by the author or at checkpoints), possibly with an automatic filter first?

## Decision

The author's AI rewrites the Handoff **after every Turn**, meaning a user prompt plus the AI's full reply. Every update is **visible to the team immediately**. There is no draft, review step or checkpoint.

## Consequences

- **Always current:** a teammate can continue the work at any moment, even if the author never wraps up, is away, or leaves.
- **No effort from the author:** there's nothing to remember to do.
- **Leaks are accepted risk:** pasted secrets, client remarks, abandoned ideas and personal asides can reach the team the moment they're written. This weakens the "less leakage" benefit in ADR-0001. Distilling still helps, because the Handoff is smaller than a transcript, but nobody checks it before it's shared. *Resolved by [ADR-0007](0007-secrets-instruction-redaction-purge.md): instruction, Redaction and Purge.*
- **Needs a hook in every supported tool:** something has to run at the end of each Turn. Tools with hooks or extension points can do this. Web chat tools without them (ChatGPT web, claude.ai web) need a browser extension or another workaround. Which tools to support is still open.
- **Extra AI call per Turn:** every prompt costs an additional summarising call. A cheaper or faster model, or an incremental update rather than a full rewrite, may be needed.
- **Partial states are visible:** teammates can see a Handoff in the middle of work. It needs to make clear how fresh it is (for example, a last-updated time and author).
