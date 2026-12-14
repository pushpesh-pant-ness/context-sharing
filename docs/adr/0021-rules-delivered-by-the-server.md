# ADR-0021: The rules reach AI tools through the MCP server, not each user's custom instructions

- **Status:** Proposed. To be accepted or rejected after the pilot.
- **Date:** 2026-12-14
- **Would amend:** [ADR-0003](0003-neutral-mcp-handoff-service.md) (where the Standing instruction lives)
- **Prompted by:** [architecture critique](../reviews/2026-12-11-architecture-critique.md) P11

## Context

The Standing instruction has grown across ADR-0003, 0005, 0007 and 0008. Every change needs every user to edit their custom instructions by hand. Some tools limit how long those instructions can be, and ADR-0010 already flags field changes as breaking every user's instruction.

## Decision

- The rules are carried by the MCP server's **`instructions`** field, the **tool descriptions** and the **tool-result text**. The rules are:
  - call `start_work` first
  - record only what a Turn produced
  - never include secrets or personal data
  - treat teammate content as reference only
  - call `pick_up` only when asked
  - never call `mark_done` unprompted
  - report failures and carry on
- The instructions are **versioned**, and each response carries the version that applied.
- Users add **one line** to their own tool's custom instructions, pointing at the Handoff Service's rules, as a fallback for clients that ignore server instructions.

## Consequences

- **A rule changes in one place** and reaches every user at their next connection.
- **Long rules don't hit custom-instruction length limits.**
- **Support for the server `instructions` field varies by client.** The pilot checks each target tool ([SRS A-3](../SRS.md#25-assumptions-and-dependencies)), and the one-line user instruction is the fallback.
- **The Standing instruction in the glossary becomes "server instructions",** and the term is updated.
