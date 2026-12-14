# Handoff Service: documentation

A tool-neutral MCP service that lets teammates using different AI tools pick up each other's work. **Status: design only, nothing is built.**

## Start here

| Document | What it is | Status |
|---|---|---|
| [Glossary](../CONTEXT.md) | The words we use and what they mean | current |
| [SRS](SRS.md) | Software Requirements Specification: scope, actors, MCP interface, functional and non-functional requirements, pilot acceptance, open issues, traceability | draft 0.1 |
| [Architecture](architecture.md) | System context, containers, modules and seams, runtime sequences, security model, deployment | draft |
| [Database](database.md) | ER diagram, tables, Entry lifecycle, roles and privileges, jobs, sizing | draft |
| [`db/schema.sql`](db/schema.sql), [`db/roles.sql`](db/roles.sql) | PostgreSQL 16 DDL | tested |
| [`db/invariant-tests.sql`](db/invariant-tests.sql) | 23 checks that the database enforces its rules | passed 2026-12-14 on `postgres:16` |
| [Azure deployment](handoff-service-azure-architecture.html) | Styled deployment diagram and "what lives where" table | updated 2026-12-14 |
| [Interactive flow](handoff-service-flow.html) | Clickable architecture, a day-in-the-life scenario, nine stages with sample payloads | updated 2026-12-14 |
| [ADRs](adr/) | Every design decision, with options and consequences | see below |
| [Architecture critique](reviews/2026-12-11-architecture-critique.md) | Review of ADR-0001 to ADR-0014 that prompted ADR-0015 to ADR-0022 | historical record |

## Design baseline

The design is **ADR-0001 to ADR-0014, as changed by ADR-0015 to ADR-0022.** The SRS, architecture, database, glossary and both HTML pages all describe this baseline.

ADR-0015 to ADR-0022 are **Proposed**. They record the critique's recommendations, which the HTML diagrams already showed but no ADR had recorded. They become Accepted, or are dropped, after the pilot measurements in [SRS §8](SRS.md#8-acceptance-pilot-measurements). The Accepted ADRs they would change keep their status, with a "Proposed change" line pointing to the new ADR. ADR-0013 (hosting) is also still Proposed.

| ADR | Decision | Status |
|---|---|---|
| [0001](adr/0001-share-handoffs-not-transcripts.md) | Share distilled Handoffs with Artifact links, not transcripts | Accepted |
| [0002](adr/0002-live-handoff-updated-every-turn.md) | The Handoff is live, updated after every Turn | Accepted; would be superseded in part by 0015, 0016 |
| [0003](adr/0003-neutral-mcp-handoff-service.md) | One neutral Handoff Service over MCP | Accepted; amended by 0015, 0021 |
| [0004](adr/0004-one-handoff-per-work-item-grouped-by-project.md) | One Handoff per Work Item, grouped under a Project | Accepted; amended by 0017 |
| [0005](adr/0005-versioned-updates-reject-stale-ai-merges.md) | Versioned updates; stale updates rejected, AI merges | Accepted; would be superseded by 0015 |
| [0006](adr/0006-explicit-project-membership.md) | Access by explicit Project membership | Accepted; amended by 0019 |
| [0007](adr/0007-secrets-instruction-redaction-purge.md) | Instruction, Redaction and Purge | Accepted; amended by 0020 |
| [0008](adr/0008-pick-up-on-request-handoff-is-reference-only.md) | Pick up on request; reference only | Accepted; settled by 0018 |
| [0009](adr/0009-work-item-service-id-plus-aliases.md) | Work Items have a service ID, a title and Aliases | Accepted; amended by 0022 |
| [0010](adr/0010-handoff-format-fixed-fields-markdown.md) | Fixed fields of short Markdown | Accepted; amended by 0015 |
| [0011](adr/0011-work-item-status-open-done.md) | Open / Done Status | Accepted; amended by 0022 |
| [0012](adr/0012-build-new-handoff-service.md) | Build new rather than extend team-context | Accepted |
| [0013](adr/0013-hosting-central-in-ness-cloud.md) | Host centrally in Ness's Azure tenant | **Proposed** |
| [0014](adr/0014-anyone-creates-projects-owners-manage-members.md) | Anyone creates Projects; owners manage members | Accepted; amended by 0019, 0020 |
| [0015](adr/0015-typed-append-only-entries.md) | Typed, append-only Entries plus Current state per person | **Proposed** |
| [0016](adr/0016-private-draft-publish-at-checkpoints.md) | Private draft, published at checkpoints | **Proposed** |
| [0017](adr/0017-bind-each-chat-to-one-work-item-on-the-server.md) | Each chat bound to one Work Item on the server | **Proposed** |
| [0018](adr/0018-notice-first-content-on-pick-up.md) | Notice first; content on pick-up, in an untrusted envelope | **Proposed** |
| [0019](adr/0019-access-from-entra-groups-and-approved-ai-tools.md) | Entra groups plus approved AI tools per Project | **Proposed** |
| [0020](adr/0020-content-guard-on-write-soft-purge-retention.md) | Content guard on write, soft Purge, retention | **Proposed** |
| [0021](adr/0021-rules-delivered-by-the-server.md) | Rules delivered by the MCP server | **Proposed** |
| [0022](adr/0022-tracker-issue-is-the-work-item.md) | A tracker issue is the Work Item when one exists | **Proposed** |

## What changed on 2026-12-14

- **Added** the SRS, architecture, database documents, DDL and invariant tests.
- **Added** ADR-0015 to ADR-0022 (Proposed), with pointers from the ADRs they would change.
- **Glossary updated:** new terms (Entry, Current state, Draft, Checkpoint, Session, Notice, Approved AI tool, Content guard, Retention, Server instructions), and changed terms (Version, Stale update, Purge) marked as proposed.
- **Corrections to the earlier diagrams**, which the database design showed were inconsistent:
  - The content guard runs **on every write, before storage**, not at publish. Otherwise unredacted secrets would sit in draft rows and backups, and the app role couldn't rewrite content anyway.
  - A question's answer is a **new `answer` entry**. Before, the question's status and answer were rewritable, which broke append-only. `resolve_question` is replaced by `discard_draft` in the tool list, and `create_project` and `update_project` are listed.
  - The Azure page lists five more tables: `users`, `project_groups`, `project_sources`, `guard_terms` and `trackers`.

## Not part of this design

`../Team knowledge layer for AI.png` is an **earlier, separate concept**: a curated team knowledge base with human review of captured AI output, ingestion workers and a search index. The Handoff Service design (ADR-0001 onwards) replaced it. It is kept for reference only. Where it differs (reviewed capture queue, document ingestion, vector search), this documentation wins.
