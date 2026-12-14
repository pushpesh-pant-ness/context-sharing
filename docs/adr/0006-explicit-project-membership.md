# ADR-0006: Access by explicit Project membership, closed by default

- **Status:** Accepted
- **Date:** 2026-12-11
- **Proposed change:** [ADR-0019](0019-access-from-entra-groups-and-approved-ai-tools.md) would add membership from Entra groups and a per-Project list of approved AI tools.

## Context

Handoffs are live and unreviewed ([ADR-0002](0002-live-handoff-updated-every-turn.md)), so whoever can read a Project sees each update the moment it's written. The options were:
- everyone in the organisation
- explicit Project members
- copying permissions from the Project's source system (repo, Jira, SharePoint)
- anyone with the link

## Decision

- **Explicit Project membership.** People are added to each Project, and only members can read or write its Handoffs.
- **Closed by default.** A new Project's only member is its creator. *Who manages members is set in [ADR-0014](0014-anyone-creates-projects-owners-manage-members.md): Project owners.*
- **Members can read and write;** there's no separate viewer role.
- **Sign-in with company accounts** (for example Microsoft Entra ID). Each Version's author is the verified signed-in person, never a name the AI tool supplies. *This was taken as the default, since a Version's author has to be trustworthy; revisit if an identity provider can't be used.*

## Consequences

- **Leaks reach the smallest audience the model allows:** an unreviewed update is seen only by members of that Project.
- **Simple to build and to reason about.**
- **The member list is separate and will drift** from who actually works on the Project. Someone has to keep it current, and people who've left a team keep access until they're removed.
- **Copying permissions from the source system** (repo, Jira) is *not* decided. It's a possible later step if keeping the list current becomes a burden.
- **Every AI tool needs the user's credentials** to call the Handoff Service over MCP. That means sign-in (OAuth) support in each MCP client, which most clients have, but locked-down tools may not.
