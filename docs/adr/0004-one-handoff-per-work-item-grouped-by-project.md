# ADR-0004: One Handoff per Work Item, grouped under a Project

- **Status:** Accepted
- **Date:** 2026-12-11
- **Proposed change:** [ADR-0017](0017-bind-each-chat-to-one-work-item-on-the-server.md) would bind each chat to one Work Item on the server instead of the AI remembering its choice.

## Context

The Handoff Service ([ADR-0003](0003-neutral-mcp-handoff-service.md)) needs a key for each Handoff, and each user's AI has to know which Handoff to update after every Turn. The options were one Handoff per person, per conversation, per Project/repo, or per Work Item.

## Decision

- **One Handoff per Work Item:** a task, ticket, feature or branch.
- **Work Items are grouped under a Project** (product, service or repo). A Project is only a grouping and has no Handoff of its own.
- **The AI picks the Work Item at the start of a conversation** in one of two ways:
  - It works it out from what it can see (git branch, ticket ID mentioned in the chat).
  - It asks the user: "Which work item is this? `<candidates>`, or start a new one?"
- **Continuing is just updating:** when a second person's AI updates an existing Work Item's Handoff, the work has been handed off. No special transfer step is needed.

## Consequences

- **Matches how work is actually passed on:** people hand over tasks, not "everything I'm doing" or "this chat."
- **Survives switching tools and chats:** the trail is tied to the Work Item, not to a conversation or tool. A teammate on a different AI continues the same Handoff.
- **Easy to find:** `list_handoffs(project)` gives an overview of a Project.
- **Several people can write to one Handoff**, so updates at the same moment are possible. How they're handled is still open.
- **Work Item IDs need conventions:** whether ticket IDs and branch names refer to the same Work Item, and what an ad-hoc Work Item without a ticket is called. *Resolved by [ADR-0009](0009-work-item-service-id-plus-aliases.md): a service ID, a title and Aliases.*
- **Work that spans several Work Items** isn't modelled. Each Work Item's Handoff has to link to the others itself.
