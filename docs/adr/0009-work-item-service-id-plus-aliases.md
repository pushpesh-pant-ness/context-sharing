# ADR-0009: Work Items have a service ID, a title and Aliases

- **Status:** Accepted
- **Date:** 2026-12-11
- **Proposed change:** [ADR-0022](0022-tracker-issue-is-the-work-item.md) would make a linked tracker ticket the Work Item's key.
- **Resolves:** the open naming-convention point in [ADR-0004](0004-one-handoff-per-work-item-grouped-by-project.md)

## Context

Users pick up Handoffs by naming the Work Item ([ADR-0008](0008-pick-up-on-request-handoff-is-reference-only.md)). The same piece of work goes by several names: a ticket key (`PROJ-123`), a branch (`feature/proj-123-export`), a PR, a plain title ("invoice export"). If these aren't tied together, one piece of work splits into several Handoffs. The options were:
- a free-text name
- a required ticket key
- a service ID plus Aliases

## Decision

- The Handoff Service gives each Work Item its **own ID** and a **title**.
- A Work Item has any number of **Aliases**: ticket keys, branch names, PR links, alternative titles.
- **Lookup works by ID, title or any Alias.**
- **The AI adds an Alias** when it spots a new identifier for the Work Item it's working on (for example, a new branch or a PR it opened).
- **Each Alias belongs to exactly one Work Item** within a Project. If the AI tries to add an Alias that's already taken, the service refuses, and the AI asks the user rather than guessing.
- **No silent creation:** when a lookup finds nothing, the AI asks the user before creating a new Work Item, and offers close matches.
- **A ticket is optional:** a Work Item can exist with only a title.

## Consequences

- **Fewer duplicates:** "PROJ-123", the branch and the title all lead to the same Handoff.
- **Quick work without a ticket gets Handoffs too.**
- **Working out the Work Item** ([ADR-0004](0004-one-handoff-per-work-item-grouped-by-project.md)) becomes an Alias lookup, for example on the current git branch.
- **Duplicates are still possible** when a user confirms creating a new Work Item instead of picking a close match. Merging two Work Items, and their histories, isn't designed yet.
- **Aliases are only unique within a Project.** The same branch name in two repos refers to two different Work Items, which is correct, so lookups must always name the Project.
- **The service needs fuzzy matching on titles** to offer close matches, not just exact lookup.
