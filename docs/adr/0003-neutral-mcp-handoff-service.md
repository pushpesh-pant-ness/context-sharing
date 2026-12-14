# ADR-0003: One neutral Handoff Service over MCP, written by the user's own AI

- **Status:** Accepted
- **Date:** 2026-12-11
- **Proposed change:** The tools `read_handoff`, `update_handoff` and `list_handoffs` would become the tools in [SRS §3.1](../SRS.md#31-mcp-tool-interface) under [ADR-0015](0015-typed-append-only-entries.md), and the Standing instruction would move into the server under [ADR-0021](0021-rules-delivered-by-the-server.md).

## Context

[ADR-0002](0002-live-handoff-updated-every-turn.md) requires the Handoff to update after every Turn. Team members use AI tools and models that vary and can't be listed in advance. So we can't build on hooks written for each tool or on one fixed summarising model.

## Decision

- There is **one neutral Handoff Service**, reached over **MCP**. It offers `read_handoff`, `update_handoff` and `list_handoffs`.
- **The user's own AI writes the Handoff.** A **Standing instruction** in each tool's custom instructions tells the AI to call `update_handoff` at the end of every Turn, filling in the fixed sections.
- **Enforcing hooks** are optional extras for tools that support them (for example, the Claude Code `Stop` hook). They are never required.

## Consequences

- **Works with any tool or model that supports MCP**, including ones that don't exist yet. No code is needed for each tool.
- **No extra AI call per Turn:** the model already in the conversation writes the update as part of its reply. This resolves the cost concern in ADR-0002.
- **Updates are requested, not guaranteed:** models sometimes skip tool calls, especially in long chats. The rule "after every Turn" is reliable only where an Enforcing hook exists. *This was taken as the default; revisit it if updating after every Turn must be guaranteed.*
- **Quality depends on the model:** a weaker model writes a weaker Handoff. The fixed sections (Goal, Done, Decisions, Dead ends, Current state, Next steps, Artifact links) limit the damage. The service should reject updates that are missing required sections. *[ADR-0010](0010-handoff-format-fixed-fields-markdown.md) makes this a check on fixed fields.*
- **Tools without MCP** (some locked-down company chat tools) aren't covered. They fall back to copying and pasting, or nothing.
- **The service is now a single dependency** for the whole team: it needs to be hosted, have authentication, be available and be backed up.
