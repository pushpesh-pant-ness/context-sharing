# ADR-0012: Build a new Handoff Service rather than extend team-context

- **Status:** Accepted
- **Date:** 2026-12-11

## Context

An existing **team-context** MCP plugin offers "shared handoff notes from teammates' Claude Code sessions" (`share_note`, `get_notes`, `search_notes`, `list_projects`, `delete_note`). It overlaps with this design but differs from it in important ways:
- **Unit:** many notes per project, rather than one Handoff per Work Item with fixed fields ([ADR-0004](0004-one-handoff-per-work-item-grouped-by-project.md), [ADR-0010](0010-handoff-format-fixed-fields-markdown.md)).
- **Writing:** the user approves before sharing, rather than live updates after every Turn ([ADR-0002](0002-live-handoff-updated-every-turn.md)).
- **History:** single notes, rather than Versions with stale updates rejected ([ADR-0005](0005-versioned-updates-reject-stale-ai-merges.md)).
- **Tools:** Claude Code, rather than any tool that supports MCP ([ADR-0003](0003-neutral-mcp-handoff-service.md)).

The options were:
- build new
- extend team-context
- run both side by side for different purposes

## Decision

**Build a new Handoff Service**, designed around ADRs 0001–0011. It doesn't depend on team-context, share its data model or reuse its code.

## Consequences

- **The design isn't constrained** by a reviewed-notes model built for Claude Code only.
- **Everything is built from scratch:** the MCP server, storage, sign-in, Redaction, Versions, Aliases and Status.
- **Two similar tools may exist at once.** People who have team-context installed will see "handoff notes" next to Handoffs, and AIs may call the wrong tools. Tool names and descriptions in the Handoff Service must be clearly different, and the glossary avoids calling Handoffs "notes".
- **Nothing is migrated:** existing team-context notes stay where they are. Bringing them across can be decided later if it's needed.
- **team-context is still useful as a reference** for what worked in practice (MCP tool shapes, projects), even though no code is shared.
