# ADR-0011: Work Items have an Open / Done Status, and an update reopens a Done item

- **Status:** Accepted
- **Date:** 2026-12-11
- **Proposed change:** [ADR-0022](0022-tracker-issue-is-the-work-item.md) would make Status follow the ticket for tracker-linked Work Items.

## Context

Without a lifecycle, `list_handoffs(project)` mixes active work with work finished months ago, and nothing distinguishes "finished" from "abandoned". The options were:
- no states, sorted by last update
- an Open / Done Status set by the user
- Status copied from the ticket tracker
- archiving automatically after a period of inactivity

## Decision

- A Work Item has a **Status: Open or Done.** New Work Items start Open.
- **A person marks it Done**, directly or by telling their AI ("mark PROJ-123 done"). The AI never marks a Work Item Done on its own initiative.
- **Done Work Items are hidden from the default `list_handoffs`,** but can still be found by ID, title or Alias and can still be picked up.
- **Any `update_handoff` on a Done Work Item reopens it.** The reopen is recorded in the Version history.
- **Every Work Item shows its age since the last update** (for example, "last updated 23 days ago") so stalled work stands out. Nothing is archived automatically.

## Consequences

- **Lists stay focused** on active work.
- **Only a person decides when work is finished,** so paused work is never mistaken for finished work.
- **Reopening is automatic,** so returning to old work needs no special step and doesn't lose track.
- **Abandoned work stays Open** until someone marks it Done. The "last updated" age is the only signal, so lists can still fill with stale Open items if nobody tidies them.
- **"Abandoned" and "finished" are both Done.** If the difference matters later, the Done Status could gain a reason.
- **Copying Status from ticket trackers is not decided.** It could be added later through Aliases ([ADR-0009](0009-work-item-service-id-plus-aliases.md)) without a redesign.
