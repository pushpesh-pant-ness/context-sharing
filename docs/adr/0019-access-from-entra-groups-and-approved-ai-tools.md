# ADR-0019: Membership comes from Entra groups as well as manual lists, and each Project approves its AI tools

- **Status:** Proposed. To be accepted or rejected after the pilot.
- **Date:** 2026-12-14
- **Would amend:** [ADR-0006](0006-explicit-project-membership.md), [ADR-0014](0014-anyone-creates-projects-owners-manage-members.md)
- **Prompted by:** [architecture critique](../reviews/2026-12-11-architecture-critique.md) P4 (read side), P9, and its note on Entra ID and MCP OAuth

## Context

ADR-0006 uses hand-kept member lists, and admits they will drift and that leavers keep access until removed. Nothing limits *which AI tool* can read a client Project. Any MCP client with the user's token could pull client data into an AI vendor the client hasn't approved, and the tool name on each Version is whatever the client says it is. Also, Entra ID doesn't provide the dynamic client registration that MCP clients expect.

## Decision

- An **OAuth proxy** sits between MCP clients and Entra ID. It signs people in with Entra and accepts client registration **only for AI tools pre-approved** by the service admin. Each approved tool has a registry entry.
- Every token carries the verified person and the AI tool **from the client registration**, which is what entries record.
- Owners can link **Entra groups** to a Project as `member` or `owner`. A nightly sync, plus a check at sign-in, keeps membership current. Manual members and owners (ADR-0014) still work alongside groups.
- Each Project has an **approved AI tools list**. It defaults to every tool approved organisation-wide, and owners can narrow it. A call from a tool not on the list is refused with a reason.
- Disabled accounts are refused, whatever rows exist.
- The last-owner rule from ADR-0014 stays. A service admin can break glass for a Project whose owners are all disabled.

## Consequences

- **Leavers lose access** when Entra disables them or removes them from a group, with no owner action.
- **Client data reaches only approved AI vendors.** Per-client restrictions can be honoured at Project level.
- **The proxy is another component to build and run.** It's on the critical path, so the pilot must check it with every target client first ([SRS OI-2](../SRS.md#9-open-issues)).
- **Group-based access depends on group hygiene in Entra,** which IT owns. Manual members cover cases where no suitable group exists.
- **Copying permissions from repos or trackers is still not done.** Entra groups are the chosen source.
