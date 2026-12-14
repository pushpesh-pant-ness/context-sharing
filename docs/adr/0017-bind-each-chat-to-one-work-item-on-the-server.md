# ADR-0017: Each chat is bound to one Work Item on the server

- **Status:** Proposed. To be accepted or rejected after the pilot.
- **Date:** 2026-12-14
- **Would amend:** [ADR-0004](0004-one-handoff-per-work-item-grouped-by-project.md) (how the AI picks the Work Item)
- **Prompted by:** [architecture critique](../reviews/2026-12-11-architecture-critique.md) P5

## Context

Under ADR-0004 the AI works out the Work Item and must remember it for the rest of the conversation, passing the Project and Work Item on every write. In chat tools there is no git branch, topics drift, and context compaction can make the model forget its choice. A person who belongs to two client Projects could then write client A's details into client B's Project, where client B's team sees them.

## Decision

- The AI calls **`start_work`** once with the signals it can see (repo, branch, ticket key, title hint). The service resolves them, considering only Projects the caller belongs to, and creates a **session** bound to exactly one Work Item.
- Every later write carries the **session id only**. The Project and Work Item come from the session, never from the model.
- Binding to a Work Item in **another Project** needs `switch_work` with the user's explicit confirmation. Switching within one Project needs no confirmation, but is recorded.
- If signals match Work Items in two of the caller's Projects, the service refuses to guess and the AI asks the user.
- Every response names the bound Work Item and Project, so the user can see where writes go.

## Consequences

- **A forgetful or confused model can't write to another Project.** The worst case is a write to the wrong Work Item within the bound Project.
- **One extra call at the start of a chat.** It returns the notice ([ADR-0018](0018-notice-first-content-on-pick-up.md)), so it does useful work too.
- **Sessions expire** with the token. A long-lived chat may need to call `start_work` again, which the server instructions explain.
- **Chats that really span two Work Items** must switch explicitly. That costs a little friction and makes the switch visible.
