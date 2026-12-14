# ADR-0022: When a tracker issue exists, it is the Work Item

- **Status:** Proposed. To be accepted or rejected after the pilot.
- **Date:** 2026-12-14
- **Would amend:** [ADR-0009](0009-work-item-service-id-plus-aliases.md), [ADR-0011](0011-work-item-status-open-done.md)
- **Prompted by:** [architecture critique](../reviews/2026-12-11-architecture-critique.md) P9

## Context

Work Items with ids, titles, Aliases and Open/Done Status amount to a small issue tracker next to the real one. ADR-0011 lets the two disagree: a ticket can be closed while its Work Item is Open, or the other way round.

## Decision

- A Project can link a **tracker project** (Jira or Azure DevOps). When a ticket key resolves through a linked tracker, **that ticket is the Work Item's key**, and its title is read from the tracker.
- For tracker-linked Work Items, **Status follows the ticket.** `mark_done` is refused with "close the ticket instead", and writing to a closed ticket's Work Item doesn't reopen the ticket. The notice shows the ticket's status.
- Work without a ticket keeps a **service id and a title** (ADR-0009), and Open/Done works as in ADR-0011.
- Access to trackers is **read-only**, with service credentials kept in Key Vault.

## Consequences

- **Status can't disagree** with the tracker for ticketed work.
- **Fewer duplicates:** the ticket key is the natural key.
- **A dependency on tracker availability and credentials.** When the tracker is down, the last synced status is shown with its age.
- **The client's tracker may not be Ness's.** Projects without a linked tracker work as before.
- **Mirroring summaries onto tickets** is not decided ([SRS OI-7](../SRS.md#9-open-issues)).
