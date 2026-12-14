# ADR-0013: Host the Handoff Service centrally in Ness's own cloud

- **Status:** Proposed. Leaning towards this option; the decision and the owner will be confirmed later.
- **Date:** 2026-12-11

## Context

Handoffs are live and unreviewed ([ADR-0002](0002-live-handoff-updated-every-turn.md)) and will contain client project details. So where the data is stored matters as much as the technology. The options were:
- **Central, in Ness's own cloud:** one service, company sign-in, a managed database and backups.
- **A separate copy for each team or client.**
- **Stored in the project's git repo:** this conflicts with ADR-0002 (a commit after every Turn), [ADR-0006](0006-explicit-project-membership.md) (repo access isn't Project membership) and [ADR-0007](0007-secrets-instruction-redaction-purge.md) (Purge would mean rewriting git history).
- **A third-party hosted service:** client data would leave Ness's environment.

## Proposed decision

- **One central Handoff Service** running in Ness's own cloud environment (for example, the Azure tenant that also provides Entra ID sign-in).
- A managed database with backups.
- **The code makes no assumption that only one copy exists,** so a client whose contract requires isolation could have its own copy later.

## Open

- **Confirm this option** over the alternatives.
- **Owner:** a named team responsible for uptime, Redaction rule updates, backups and Purge requests. *Not decided.*

## Consequences (if accepted)

- **One place** for Redaction, sign-in, backups, and Projects visible across teams.
- **Client data stays inside Ness's environment,** under existing security and compliance controls.
- **A single shared dependency:** if it's down, no Handoffs are written. AIs must keep working and say clearly that the update failed, rather than blocking the user.
- **Needs an owner before launch.** Without one, the redaction rules get out of date and Purge requests go unanswered.
