# ADR-0001: Share distilled Handoffs with Artifact links, not transcripts

- **Status:** Accepted
- **Date:** 2026-12-11

## Context

Team members use different AI tools. When one person stops working on something, another should be able to continue it without starting over. We had to decide what "context" actually gets shared. The options were:

1. Raw transcripts of the AI conversation
2. A distilled Handoff (goal, done, decisions, dead ends, current state, next steps)
3. The work Artifacts themselves (code, docs, files)
4. Agent setup (instructions, rules, memory)

## Decision

The shared unit is a **Handoff**: a distilled, tool-neutral summary that **links to** the relevant Artifacts instead of copying them.

## Consequences

- **Tool-neutral by construction:** a Handoff is structured text, so every AI tool can read and write it. Raw transcript formats differ per tool and would need a converter for each one.
- **Small and focused:** whoever picks up the work reads the reasoning, not hours of chat noise.
- **Less leakage:** pasted secrets, abandoned prompts and personal asides stay out of what gets shared. *Weakened by [ADR-0002](0002-live-handoff-updated-every-turn.md): Handoffs are now published without review, so distilling is the only protection.*
- **Artifacts stay where they are:** git, Drive and similar systems remain the source of truth. A Handoff can't drift from an Artifact because it doesn't keep its own copy.
- **Cost: someone or something has to do the distilling.** Detail lost in distillation can't be recovered from the Handoff. Who writes the Handoff, and when, is still open.
- **Agent setup is out of scope** and needs its own decision if it comes up.
