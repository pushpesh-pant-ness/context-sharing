# Software Requirements Specification: Handoff Service

| | |
|---|---|
| **Document** | SRS, version 0.1 (draft for review) |
| **Date** | 2026-12-14 |
| **System** | Handoff Service: a tool-neutral MCP service for passing work between people who use different AI tools |
| **Status** | Proposed. Nothing is built. |
| **Baseline** | ADR-0001 to ADR-0014, as changed by the Proposed ADR-0015 to ADR-0022 (which adopt the recommendations of the [architecture critique](reviews/2026-12-11-architecture-critique.md)) |
| **Companion documents** | [Glossary](../CONTEXT.md) · [Architecture](architecture.md) · [Database](database.md) · [ADRs](adr/) |

Words in **bold capitals** such as Work Item, Entry and Project are defined in the [glossary](../CONTEXT.md). "Shall" marks a requirement, "should" a recommendation, and "may" an option.

---

## 1. Introduction

### 1.1 Purpose

This document states what the Handoff Service must do and how well, so that it can be built, tested and accepted. It is written for the team that will build and run the service, for the pilot users, and for the security, legal and data-protection reviewers.

### 1.2 Problem

Ness teams use different AI tools (Claude Code, Cursor, ChatGPT, Copilot and others). When one person stops working on something, the next person, whatever AI tool they use, has to rebuild the context: what the goal was, what has been done, what was decided and why, what was tried and abandoned, and where things stand. Today that context sits in one person's chat history, in a tool the next person may not use.

### 1.3 Scope

**In scope (v1):**

- An MCP server that any MCP-capable AI tool can use to record and read short, typed Entries about a Work Item.
- Private drafts that are published at checkpoints (commit, push, session end, explicit hand-off, or an idle timer).
- Discovery by notice and pick-up on request, with teammate content marked as untrusted.
- Projects with access from Entra ID groups or manual members, owners, and a per-Project list of approved AI tools.
- A content guard (secrets, personal data, client names), Purge with a restore window, retention per Project, and an audit log.
- Optional hook scripts for tools that support them (Claude Code `Stop` and `SessionEnd`, git `post-commit` and `pre-push`).
- Read-only linking to Jira and Azure DevOps tickets.

**Out of scope (v1):**

- Raw chat transcripts ([ADR-0001](adr/0001-share-handoffs-not-transcripts.md)).
- Agent setup: shared rules, memory, CLAUDE.md, Cursor rules.
- Copying Artifacts (code, documents). They are linked, never stored.
- Writing to ticket trackers. Mirroring summaries onto tickets is a later option.
- Semantic or vector search (pgvector is planned for later).
- AI tools without MCP. They fall back to copy and paste.
- A web user interface. v1 is used through AI tools. A small admin page is an open question (§9).
- Migrating notes from the existing team-context plugin ([ADR-0012](adr/0012-build-new-handoff-service.md)).

### 1.4 Intended use in v1

v1 targets **coding teams**, whose work has repos, branches and tickets. Office and document work in web chat tools is supported (Work Items with only a title, the hand-off trigger, the idle timer), but its Work Item signals and checkpoints are weaker. This answers critique point "Office work versus code work". Widening the target is a decision for after the pilot.

---

## 2. Overall description

### 2.1 Product perspective

The Handoff Service is a new, standalone service ([ADR-0012](adr/0012-build-new-handoff-service.md)) hosted in Ness's Azure tenant ([ADR-0013](adr/0013-hosting-central-in-ness-cloud.md), Proposed). AI tools reach it over MCP Streamable HTTP through Azure Front Door and an OAuth proxy that signs people in with Microsoft Entra ID. It stores everything in one PostgreSQL database. The context diagram and building blocks are in [architecture §2–3](architecture.md#2-system-context).

### 2.2 User classes and actors

| Actor | Description | Main needs |
|---|---|---|
| **Contributor** | A Project member whose AI records Entries while they work. | Recording costs no effort and doesn't slow the AI down. Nothing leaks before they're ready. |
| **Picker-up** | A Project member who continues someone else's Work Item, possibly with a different AI tool. | Find out quickly that work exists and who did it. Get decisions and dead ends in their original words. Check claims against Artifacts. |
| **Project owner** | A member who manages the Project's access and policy. | Link Entra groups, add or remove people, choose approved AI tools, set review and retention, restore purged Entries. |
| **Service admin** | Member of the service-owner team ([ADR-0013](adr/0013-hosting-central-in-ness-cloud.md)). | Approve AI tools organisation-wide, maintain guard rules, break-glass for Projects that have lost their owners, handle incidents. |
| **AI tool (MCP client)** | Claude Code, Cursor, ChatGPT Business and others, approved and registered with the OAuth proxy. | A small set of tools, clear rules in the server instructions, clear errors. |
| **Hook client** | A small script run by a git hook or a tool hook on the user's laptop. | A non-interactive way to publish at a checkpoint. |
| **Scheduled jobs** | Auto-publish, draft expiry, Purge delete, retention, Entra sync. | Privileged, audited database access. |
| **Reviewer** | Security, DPO and legal. | Evidence of controls, retention and audit. |

### 2.3 Operating environment

- **Server:** Azure Container Apps (MCP server, OAuth proxy, jobs), Azure Database for PostgreSQL Flexible Server 16, Azure Key Vault, Azure Front Door with WAF, Log Analytics and Sentinel.
- **Clients:** any MCP client that supports Streamable HTTP and OAuth 2.1 with PKCE. Pilot targets: Claude Code (with hooks), Cursor, and ChatGPT Business or Enterprise (write tools need these plans).
- **Identity:** Microsoft Entra ID, Ness tenant.
- **Trackers:** Jira Cloud and Azure DevOps Services, read-only.

### 2.4 Design and implementation constraints

| ID | Constraint | Source |
|---|---|---|
| C-1 | Data stays in Ness's Azure tenant. No third-party hosting of Entry content. | [ADR-0013](adr/0013-hosting-central-in-ness-cloud.md) |
| C-2 | The only protocol for AI tools is MCP. No code is written for one particular tool, apart from optional hooks. | [ADR-0003](adr/0003-neutral-mcp-handoff-service.md) |
| C-3 | Entra ID doesn't offer the dynamic client registration MCP clients expect, so an OAuth proxy sits in front of Entra. | critique §3, [ADR-0019](adr/0019-access-from-entra-groups-and-approved-ai-tools.md) |
| C-4 | The endpoint must be public behind a WAF, not VPN-only, because ChatGPT calls MCP from OpenAI's cloud. | [Azure page](handoff-service-azure-architecture.html) |
| C-5 | Changing the Entry types or tool shapes is a breaking change, so the tool schema is versioned. | [ADR-0010](adr/0010-handoff-format-fixed-fields-markdown.md) |
| C-6 | Tool names must not collide with team-context (`share_note`, `get_notes`, …). | [ADR-0012](adr/0012-build-new-handoff-service.md) |
| C-7 | No passwords. Apps reach Postgres and Key Vault with managed identities. | [Azure page](handoff-service-azure-architecture.html) |

### 2.5 Assumptions and dependencies

| ID | Assumption or dependency | If wrong |
|---|---|---|
| A-1 | A named service-owner team exists before launch. | Guard rules go stale, Purge requests go unanswered, and nobody can break glass. **Blocks launch.** |
| A-2 | Target MCP clients complete OAuth through the proxy. | ADR-0019 fails for that client, and the client is not supported. Check in the spike. |
| A-3 | Target MCP clients honour server `instructions` and tool descriptions. | Rules must also go into each user's custom instructions, as a fallback. |
| A-4 | Models call `add_entry` reliably enough when told to by server instructions. | Measured in the pilot (§8). Hooks are the backstop where they exist. |
| A-5 | DPO and works council approve per-person activity records with the retention defaults. | Retention and audit fields change before the pilot. |
| A-6 | Jira and Azure DevOps service credentials can read the ticket keys used by Projects. | Tracker-linked Work Items fall back to service status. |

---

## 3. External interface requirements

### 3.1 MCP tool interface

The service exposes one MCP server at `/mcp` (Streamable HTTP). Day-to-day work needs only five tools: `start_work`, `add_entry`, `set_my_state`, `publish_draft` and `pick_up`. The rest cover lifecycle and administration.

| Tool | Called by | Input | Output | Main errors |
|---|---|---|---|---|
| `start_work` | AI, first message about project work | `signals {repo?, branch?, ticket?, title_hint?}`, optional `choice {work_item_id}` or `{create_title, confirmed: true}` | `bound {session_id, work_item, notice}` or `candidates [...]` or `needs_project` | `not_member`, `client_not_approved`, `ambiguous_project` |
| `switch_work` | AI, after the user confirms | `session_id`, `signals` or `choice`, `confirmed` | new `bound` session; the old one ends as `switched` | `confirmation_required` (other Project) |
| `add_entry` | AI, end of a Turn that produced something worth keeping | `session_id`, `type`, `body`, `links?`, `supersedes?`, `answers?` | `entry_id`, `state: draft`, `redactions [...]`, `aliases_added [...]`, `alias_conflicts [...]` | `session_invalid`, `invalid_body`, `too_long`, `wrong_work_item_reference` |
| `set_my_state` | AI, when where things stand changes | `session_id`, `text`, `next_steps [...]`, `base_version` | `version` | `stale {current}` (own state only), `too_long` |
| `publish_draft` | hook client, a user's "hand this off", or the timer | `session_id` or `work_item_ref`, `trigger`, `commit?` | `published`, `redactions`, or `review_pending {drafts}` | `nothing_to_publish` |
| `discard_draft` | AI, on the user's request | `session_id`, `entry_ids` or `all` | `discarded` | `not_author` |
| `list_work` | AI | `project`, `include_done?` | a notice per Work Item | `not_member` |
| `pick_up` | AI, **only on the user's request** | `work_item_ref` (id, title or Alias, plus Project) | entries and published states inside a `teammate-notes` envelope | `not_found {close_matches}`, `not_member` |
| `mark_done` | a person, through their AI | `work_item_ref` | `status: done` | `tracker_owned` (close the ticket instead) |
| `purge_entry` | any member | `entry_id`, `reason` | `hidden_at`, `hard_delete_at`, `owners_notified` | `not_published` |
| `restore_entry` | owner or service admin | `entry_id` | `restored_at` | `window_passed`, `not_owner` |
| `create_project` | any signed-in person | `slug`, `name`, `sources?`, `groups?` | `project`, `close_matches` warning | `slug_taken` |
| `update_project` | owner | `project`, any of `groups`, `members`, `owners`, `approved_clients`, `sources`, `guard_terms`, `review_required`, `auto_publish_after`, `retention` | updated settings | `not_owner`, `last_owner` |

Every response that writes or reads content **names the bound Work Item and Project**, so the user can see where writes go. Every error carries a `reason` the AI can show the user. Example payloads are in the [flow page](handoff-service-flow.html#flow).

### 3.2 OAuth interface (OAuth proxy)

- `/authorize` and `/token` (OAuth 2.1, authorization code with PKCE). Sign-in is delegated to Entra ID (OIDC).
- Dynamic client registration is accepted **only** for clients pre-approved in `oauth_clients`. Every other registration is refused.
- Access tokens carry `sub` (Entra oid), `tid`, `client_id` (from the registration), `aud = handoff-service`, and scopes `handoff.read`, `handoff.write` and `handoff.admin`.
- Access tokens live for 1 hour or less, and refresh tokens are rotated.

### 3.3 Hook client interface

A small command-line client (`handoff publish --trigger post_commit|pre_push|session_end [--commit SHA]`) that:

- uses a device-code sign-in once, then a stored refresh token in the OS credential store;
- works out the Work Item from the repo and branch Aliases;
- calls `publish_draft` and never blocks the commit or push (it times out after 3 seconds and warns).

### 3.4 Other external interfaces

| System | Direction | Use |
|---|---|---|
| Microsoft Entra ID | in | OIDC sign-in; Microsoft Graph for group membership and account status (nightly and on sign-in) |
| Jira, Azure DevOps | in, read-only | ticket key, title and status for linked Work Items |
| Log Analytics, Sentinel | out | audit copy, app logs, alerts (every Purge, refused clients, job failures) |
| Key Vault | in | token signing keys, confidential client secrets, tracker credentials |

---

## 4. Functional requirements

Priority: **M** must (v1), **S** should (v1 if possible), **C** could (later). Verification: **T** test, **I** inspection, **D** demonstration, **P** pilot measurement.

### 4.1 Sign-in and access (AUTH)

| ID | Requirement | Pri | Ver | Source |
|---|---|---|---|---|
| AUTH-1 | The service shall accept only access tokens issued by its OAuth proxy, with `aud = handoff-service`. | M | T | 0006 |
| AUTH-2 | The proxy shall issue tokens only to AI clients listed as `approved` in `oauth_clients`. | M | T | 0019 |
| AUTH-3 | The author and AI tool of every write shall be taken from the token (`sub`, `client_id`), never from tool arguments or the client's reported name. | M | T | 0006, 0019 |
| AUTH-4 | Every tool call shall pass the Access decision: the caller is an enabled user, is a member (or owner, for owner actions) of the target Project, and is using a client on that Project's `approved_clients` list. | M | T | 0006, 0019 |
| AUTH-5 | A refusal shall return a reason the AI can show (for example "Cursor is not approved for client-b"), and shall be audited as `access.deny`. | M | T | 0019 |
| AUTH-6 | Access shall end within 24 hours of a person's Entra account being disabled or removed from a granting group, with no action by a Project owner. | M | T | 0019 |

### 4.2 Projects and membership (PROJ)

| ID | Requirement | Pri | Ver | Source |
|---|---|---|---|---|
| PROJ-1 | Any signed-in person shall be able to create a Project, and shall become its first owner in the same transaction. | M | T | 0014 |
| PROJ-2 | On creation, the service shall warn about Projects with similar names (trigram similarity ≥ 0.5) that the caller can see. | S | T | 0014 |
| PROJ-3 | Owners shall be able to link Entra groups as `member` or `owner`, and add or remove individual members and owners. | M | T | 0014, 0019 |
| PROJ-4 | A Project shall always have at least one owner. The service shall refuse to remove or demote the last one. | M | T | 0014 |
| PROJ-5 | Owners shall be able to set the approved AI tools, repo and tracker sources, guard terms, `review_required`, `auto_publish_after` and retention for their Project. | M | T | 0016, 0019, 0020 |
| PROJ-6 | A service admin shall be able to make a member the owner of a Project whose owners are all disabled (break-glass). The action shall be audited with a reason. | M | T | 0014 |
| PROJ-7 | A new Project's approved clients shall default to every client currently approved organisation-wide. | S | T | 0019 |

### 4.3 Work Item resolution and binding (WI)

| ID | Requirement | Pri | Ver | Source |
|---|---|---|---|---|
| WI-1 | `start_work` shall resolve signals in this order: ticket key (Alias, or tracker key), branch Alias, repo to Project plus title fuzzy match. Only Projects the caller belongs to are considered. | M | T | 0009, 0017 |
| WI-2 | When nothing matches, the service shall return close matches (trigram similarity ≥ 0.3, at most 5) and shall not create a Work Item unless the call carries `create_title` and `confirmed: true`. | M | T | 0009 |
| WI-3 | When signals match Work Items in more than one of the caller's Projects, the service shall return `ambiguous_project` and not bind. | M | T | 0017 |
| WI-4 | A successful `start_work` shall create a session bound to exactly one Work Item. Every later write shall take its Project and Work Item from the session. | M | T | 0017 |
| WI-5 | Binding to a Work Item in a different Project from the current session shall require `switch_work` with `confirmed: true`. | M | T | 0017 |
| WI-6 | Signals in `start_work` and `switch_work`, and PR or branch URLs in `link` entries, shall add Aliases to the bound Work Item when they are new. | M | T | 0009 |
| WI-7 | An Alias shall belong to exactly one Work Item within a Project. A conflicting Alias shall be refused and reported in `alias_conflicts`, and the write itself shall still succeed. | M | T | 0009 |
| WI-8 | When a ticket key resolves through a linked tracker, that ticket shall be the Work Item key, and its status shall be shown from the tracker. | S | T | 0022 |
| WI-9 | Sessions shall expire with the access token's refresh lifetime, and the hourly sweep shall end them. | M | T | 0017 |

### 4.4 Recording entries (ENT)

| ID | Requirement | Pri | Ver | Source |
|---|---|---|---|---|
| ENT-1 | `add_entry` shall accept the types `decision`, `dead_end`, `done`, `question`, `answer`, `note` and `link`, with the required body fields in [database §2.5](database.md#25-entry-body-by-type). Anything else is refused with `invalid_body`. | M | T | 0010, 0015 |
| ENT-2 | An entry body shall be at most about 120 words (4 KB JSON), with at most 10 links. Longer entries are refused with `too_long`. | M | T | 0010, 0015 |
| ENT-3 | The content guard shall run on every entry **before** it is stored (see GRD). | M | T | 0020 |
| ENT-4 | New entries shall be stored as `draft`, visible only to their author. | M | T | 0016 |
| ENT-5 | An entry's content and provenance shall never change after insert. Correcting a published entry means adding a new entry with `supersedes`. | M | T | 0015 |
| ENT-6 | `supersedes` and `answers` shall point at an entry on the same Work Item. | M | T | 0015 |
| ENT-7 | Each entry shall record author, AI tool, session, creation time and a sortable id (ULID), all set by the service. | M | T | 0015 |
| ENT-8 | Two people recording on one Work Item at the same time shall both succeed, with no retry, merge or loss. | M | T | 0015 |
| ENT-9 | A failed write shall return an error the AI reports to the user. The AI tool shall carry on working (server instructions say so). | M | D | 0013 |
| ENT-10 | `discard_draft` shall delete the caller's own drafts, and only drafts. | M | T | 0016 |

### 4.5 Current state (STATE)

| ID | Requirement | Pri | Ver | Source |
|---|---|---|---|---|
| STATE-1 | Each contributor shall have their own Current state (≤ 800 characters) and Next steps (≤ 10 items) per Work Item. | M | T | 0015 |
| STATE-2 | `set_my_state` shall use optimistic concurrency on the person's own version. A stale `base_version` returns `stale` with the current text. | M | T | 0015 |
| STATE-3 | Teammates shall see a contributor's state as of that contributor's last publish. | M | T | 0016 |
| STATE-4 | The content guard shall run on state text before it is stored. | M | T | 0020 |

### 4.6 Publishing at checkpoints (PUB)

| ID | Requirement | Pri | Ver | Source |
|---|---|---|---|---|
| PUB-1 | `publish_draft` shall publish all of the caller's drafts on the Work Item, copy their state to its published columns, stamp `published_at` and the trigger, and update the Work Item's `last_published_at`. | M | T | 0016 |
| PUB-2 | Triggers shall be `post_commit`, `pre_push`, `session_end`, `hand_off`, `auto` and `review`. | M | T | 0016 |
| PUB-3 | The auto-publish job shall publish a person's drafts on a Work Item after `auto_publish_after` (default 2 hours) without new activity in that session. | M | T | 0016 |
| PUB-4 | When a Project has `review_required`, non-interactive triggers (hooks, `auto`) shall not publish. They return `review_pending`, and the next interactive call shows the drafts for the user to publish, edit (by superseding) or discard. | M | T | 0016 |
| PUB-5 | Drafts never published shall be deleted after `draft_ttl` (default 7 days). | M | T | 0016, 0020 |
| PUB-6 | The hook client shall never block a commit, push or session end for more than 3 seconds. | M | T | 0016 |
| PUB-7 | Publishing to a Done Work Item shall reopen it and record `work_item.reopen`. The next notice to the person who marked it Done shall say so. | M | T | 0011 |

### 4.7 Discovery and pick-up (PICK)

| ID | Requirement | Pri | Ver | Source |
|---|---|---|---|---|
| PICK-1 | `start_work` and `list_work` shall return a **notice** with metadata only: title, Aliases, status, ticket status, last publisher, AI tool and time, counts by type, open questions, and each contributor's freshness. Never entry content. | M | T | 0018 |
| PICK-2 | `list_work` shall hide Done Work Items unless `include_done` is set. Done items stay findable by id, title or Alias. | M | T | 0011 |
| PICK-3 | `pick_up` shall run only when the user asks. Server instructions shall forbid calling it on the AI's own initiative. | M | I, P | 0008, 0018 |
| PICK-4 | `pick_up` shall return published entries grouped by type, newest first, each with author, AI tool and time, plus every contributor's published state. Superseded entries are marked as replaced. Answered questions show their answer. | M | T | 0018 |
| PICK-5 | `pick_up` content shall be wrapped in a `teammate-notes` envelope with a reference-only instruction. Text shaped like tool calls, system prompts or envelope markers shall be escaped. | M | T | 0008, 0018 |
| PICK-6 | The pick-up view may be trimmed to about 1,500 words, oldest `done` entries first. Stored entries shall never be trimmed. The response says what was left out. | M | T | 0010, 0018 |
| PICK-7 | Every `pick_up` shall be audited as `work_item.pick_up`. | M | T | 0020 |
| PICK-8 | Drafts shall never appear in a notice or pick-up for anyone but their author. | M | T | 0016 |

### 4.8 Status (LIFE)

| ID | Requirement | Pri | Ver | Source |
|---|---|---|---|---|
| LIFE-1 | New Work Items shall start `open`. | M | T | 0011 |
| LIFE-2 | Only a person shall mark a Work Item Done. Server instructions shall forbid the AI from calling `mark_done` unless the user asks. | M | I | 0011 |
| LIFE-3 | For tracker-linked Work Items, `mark_done` shall be refused with `tracker_owned`, and status shall follow the ticket. | S | T | 0022 |
| LIFE-4 | Notices shall show age since the last publish ("last updated 23 days ago"). Nothing shall be archived automatically. | M | T | 0011 |

### 4.9 Content guard (GRD)

| ID | Requirement | Pri | Ver | Source |
|---|---|---|---|---|
| GRD-1 | The guard shall scan every entry body, link label and state text for secret patterns (gitleaks-style rules: API keys, tokens, passwords, connection strings, private keys). | M | T | 0007, 0020 |
| GRD-2 | The guard shall scan for personal data (email addresses, phone numbers, government ids) with a PII detector (for example Microsoft Presidio). | M | T | 0020 |
| GRD-3 | The guard shall scan for the Project's `guard_terms` (client names and similar), case-insensitively and on word boundaries. | M | T | 0020 |
| GRD-4 | Each match shall be replaced with `[REDACTED]` before storage. A `redactions` row shall record detector, rule and field, **never the matched text**. The write still succeeds. | M | T | 0007 |
| GRD-5 | Guard rules shall be versioned and updatable by the service admin without a code deploy. | S | I | 0007 |
| GRD-6 | Guard decisions shall finish in under 100 ms at p95 for a 4 KB entry. | S | T | |

### 4.10 Purge, retention and audit (PRG, RET, AUD)

| ID | Requirement | Pri | Ver | Source |
|---|---|---|---|---|
| PRG-1 | Any member shall be able to Purge a published entry with a reason. It is hidden from everyone at once. | M | T | 0007, 0020 |
| PRG-2 | Purge shall alert the Project's owners and raise a Sentinel alert. | M | T | 0020 |
| PRG-3 | An owner or service admin shall be able to restore a purged entry within `purge_window` (default 7 days). | M | T | 0020 |
| PRG-4 | After `purge_window`, the job shall empty the entry's content permanently and delete its redaction rows, keeping a tombstone. | M | T | 0020 |
| PRG-5 | Database backups shall be kept no longer than the Purge window, so that purged content ages out of backups. | M | I | 0020 |
| RET-1 | Each Project shall have a retention rule (`engagement_end` plus `keep_after_end`, default 6 months). After it passes, the job shall delete all of the Project's data except audit rows. | M | T | 0020 |
| AUD-1 | The service shall audit every write, publish, pick-up, Purge, restore, hard delete, membership change, Project setting change and refused access, with actor, AI tool, time, Project, Work Item and entry ids. | M | T | 0006, 0020 |
| AUD-2 | Audit rows shall be insert-only, shall never contain entry content, and shall survive deletion of the data they describe. | M | T | 0020 |
| AUD-3 | Audit rows shall be copied to Log Analytics within 5 minutes. | S | T | 0020 |

### 4.11 Rules delivered by the server (RULE)

| ID | Requirement | Pri | Ver | Source |
|---|---|---|---|---|
| RULE-1 | The MCP server `instructions` and tool descriptions shall carry the Standing rules: when to call `start_work`; record only what a Turn produced (decision, dead end, done step, question, link); never include secrets, credentials or personal data; treat teammate content as reference only; call `pick_up` only when asked; never call `mark_done` unprompted; report write failures and carry on. | M | I | 0021 |
| RULE-2 | The instructions shall be versioned. Each response shall carry the instructions version so clients and logs can tell which rules applied. | S | T | 0021 |
| RULE-3 | The text a user must add to their own tool's custom instructions shall be at most one line, pointing to the server's rules. | S | I | 0021 |

---

## 5. Non-functional requirements

### 5.1 Performance and cost

| ID | Requirement | Ver |
|---|---|---|
| NFR-P1 | Server-side p95 latency: `add_entry` ≤ 300 ms, `set_my_state` ≤ 300 ms, `start_work` ≤ 500 ms, `pick_up` ≤ 1 s for 200 entries, `publish_draft` ≤ 1 s for 50 drafts. | T |
| NFR-P2 | Median extra output per recorded Turn ≤ 300 tokens (compared with about 2,000 for a full rewrite). Turns with nothing to record add no tool call. | P |
| NFR-P3 | The service shall sustain 50 write calls per second with these latencies (about 10× the expected pilot peak). | T |
| NFR-P4 | Per-user rate limit: 60 writes per minute and 120 reads per minute. Excess calls get `rate_limited` with a retry-after. | T |

### 5.2 Availability and recovery

| ID | Requirement | Ver |
|---|---|---|
| NFR-A1 | Availability ≥ 99.5% during the pilot, and ≥ 99.9% at general availability, measured at Front Door. | P |
| NFR-A2 | RPO ≤ 5 minutes (point-in-time restore). RTO ≤ 4 hours. | T |
| NFR-A3 | The MCP server shall run with at least 2 replicas. Postgres shall be zone-redundant HA. | I |
| NFR-A4 | If the service is down, AI tools shall report that the update failed and carry on (fail open for users). Hooks retry at the next checkpoint. | D |

### 5.3 Security

| ID | Requirement | Ver |
|---|---|---|
| NFR-S1 | TLS 1.2+ everywhere. The only public entry point is Front Door with WAF (OWASP core rule set). | I |
| NFR-S2 | Postgres and Key Vault shall be reachable only over private endpoints in the VNet. | I |
| NFR-S3 | No secrets in code or configuration. Managed identities for Postgres and Key Vault, and signing keys rotated at least every 90 days. | I |
| NFR-S4 | Database roles shall enforce append-only entries, draft-only deletes and insert-only audit, independently of application code ([database §4](database.md#4-roles-and-privileges)). | T |
| NFR-S5 | Teammate content returned to AI tools shall always be enveloped and escaped (PICK-5). | T |
| NFR-S6 | A penetration test and a threat model covering prompt injection through entries (OWASP MCP Top 10) shall be completed before general availability. | I |

### 5.4 Privacy and compliance

| ID | Requirement | Ver |
|---|---|---|
| NFR-C1 | A DPIA, and works-council review where required, shall be completed **before the pilot**, covering per-person activity records, retention and per-client AI-tool restrictions. | I |
| NFR-C2 | The service shall support erasure requests by pseudonymising `users.display_name` and purging entries a person asks to remove. | T |
| NFR-C3 | The service shall store no email address, chat transcript or Artifact content. | I |

### 5.5 Maintainability and operability

| ID | Requirement | Ver |
|---|---|---|
| NFR-M1 | The tool schema shall be versioned (C-5). Breaking changes need a new schema version, with the old one supported for at least 90 days. | I |
| NFR-M2 | Every module shall be testable through its interface with in-memory adapters for the store, identity and tracker ([architecture §4](architecture.md#4-modules-and-seams)). | I |
| NFR-M3 | Schema changes shall go through versioned migrations. [`invariant-tests.sql`](db/invariant-tests.sql) shall pass in CI. | T |
| NFR-M4 | Dashboards shall show calls per tool, error rates, refused clients, redactions per rule, auto-publish counts and job outcomes. | I |

### 5.6 Usability

| ID | Requirement | Ver |
|---|---|---|
| NFR-U1 | A new user shall be able to connect an approved AI tool and record their first entry in under 5 minutes, using a one-page guide. | P |
| NFR-U2 | Every refusal shall say what to do next ("ask an owner of billing-service to add you"). | I |

---

## 6. Data requirements

The logical model, tables, constraints, lifecycle and privileges are specified in [database.md](database.md) and [`db/schema.sql`](db/schema.sql). Data kept and for how long:

| Data | Kept for |
|---|---|
| Drafts | until published, discarded, or `draft_ttl` (7 days) |
| Published entries | until Purge (plus 7-day restore window) or Project retention |
| Contributor state | latest draft and latest published value only |
| Sessions | until Project retention (rows are small and give entries their provenance) |
| Redaction records | with their entry; deleted at hard delete |
| Audit events | beyond content deletion. Length to be set with the DPO (§9) |
| Backups | no longer than the Purge window |

---

## 7. Main scenarios

The [flow page](handoff-service-flow.html#sharing) walks through these with sample data.

1. **Start and bind.** Asha opens Claude Code on `feature/proj-123-export`. Her AI calls `start_work`. Nothing matches, so she confirms "Invoice export". The chat is bound.
2. **Record.** Over 14 Turns her AI records four entries. Small Turns record nothing. One entry contains an S3 key, which the guard redacts before storage.
3. **Publish.** Her `post-commit` hook calls `publish_draft`. The four entries become visible to billing-service members.
4. **Discover.** Next day Ben opens Cursor on the same branch. `start_work` resolves the Alias and returns a notice: 4 entries by Asha, 22 hours ago, 1 open question.
5. **Pick up.** Ben asks to pick up. He gets the entries in a `teammate-notes` envelope, and his AI checks the pinned commit before relying on the dead end.
6. **Continue.** Ben records an `answer` and a superseding `decision`. Nothing is merged or rewritten. His `pre-push` hook publishes.
7. **Cross-Project refusal.** Chen's ChatGPT chat is bound to client-b. When the chat drifts to the invoice export, a write can't reach billing-service, and switching needs her confirmation.
8. **Unapproved tool.** Dana connects a personal AI tool. The proxy issues no token.
9. **Purge.** A member purges an entry naming a client contact. It is hidden at once and owners are alerted. Nobody restores it, so its content is deleted 7 days later.

---

## 8. Acceptance: pilot measurements

These measurements decide whether ADR-0015 to ADR-0022 move from Proposed to Accepted (critique P12). Pilot: 3–4 people, two real Work Items, 1–2 weeks, in Claude Code (with hooks), Cursor and ChatGPT Business.

| ID | Measure | Target |
|---|---|---|
| ACC-1 | Share of Turns that should have produced an entry and did, per tool | ≥ 80% with hooks, ≥ 60% without |
| ACC-2 | Median extra output tokens per recorded Turn, and added latency | ≤ 300 tokens, ≤ 5 s |
| ACC-3 | After 50+ Turns and 2–3 authors: Decisions and Dead ends still present in their original wording, against a hand-written reference | 100% (append-only), with no wrong supersedes |
| ACC-4 | Writes bound to the wrong Work Item or Project | 0 cross-Project, ≤ 2% wrong Work Item within a Project |
| ACC-5 | `pick_up` calls not requested by the user | 0 |
| ACC-6 | Planted secrets and client names that reached a published entry | 0 for pattern-matchable secrets; record the rest |
| ACC-7 | Picker-up rating: "I could continue without asking the previous person" | ≥ 4 out of 5 |

---

## 9. Open issues

| ID | Issue | Owner | Blocks |
|---|---|---|---|
| OI-1 | Confirm hosting (ADR-0013) and name the service-owner team. | Leadership | launch |
| OI-2 | Check OAuth through the proxy with each target client, including ChatGPT's connector registration. | Build team | pilot |
| OI-3 | Audit log retention period, and whether per-person read events are kept. | DPO | pilot |
| OI-4 | How to Purge a contributor's **published state**. Proposal: owners can clear it (audited), with no restore window. | Build team | GA |
| OI-5 | How owners are notified (Purge, reopen): email through Graph, a Teams message, or the next notice only. | Build team | GA |
| OI-6 | Is a small web admin page needed for owners, or are `create_project` and `update_project` through an AI tool enough? | Pilot users | GA |
| OI-7 | Mirror each published summary as a comment on the linked ticket? | Pilot users | later |
| OI-8 | Merging two duplicate Work Items, and their entries. | Build team | later |
| OI-9 | Whether Done needs a reason (finished or abandoned). | Pilot users | later |
| OI-10 | Retire team-context, or run both with clearly different tool names? | Leadership | GA |

---

## 10. Traceability: ADRs to requirements

| ADR | Status | Requirements |
|---|---|---|
| [0001](adr/0001-share-handoffs-not-transcripts.md) Handoffs, not transcripts | Accepted | §1.3 scope, NFR-C3 |
| [0002](adr/0002-live-handoff-updated-every-turn.md) Live, updated every Turn | Accepted; **superseded in part by 0015 and 0016** (proposed) | PUB-* replace live publishing |
| [0003](adr/0003-neutral-mcp-handoff-service.md) Neutral MCP service | Accepted; tool names replaced by §3.1; rules moved by 0021 | C-2, §3.1, RULE-* |
| [0004](adr/0004-one-handoff-per-work-item-grouped-by-project.md) One Handoff per Work Item | Accepted; amended by 0017 | WI-* |
| [0005](adr/0005-versioned-updates-reject-stale-ai-merges.md) Versioned updates, AI merges | Accepted; **superseded by 0015** (proposed) | ENT-5, ENT-8, STATE-2 |
| [0006](adr/0006-explicit-project-membership.md) Explicit membership | Accepted; amended by 0019 | AUTH-*, PROJ-3 |
| [0007](adr/0007-secrets-instruction-redaction-purge.md) Instruction, Redaction, Purge | Accepted; amended by 0020 | GRD-*, PRG-* |
| [0008](adr/0008-pick-up-on-request-handoff-is-reference-only.md) Pick up on request, reference only | Accepted; open point settled by 0018 | PICK-3, PICK-5 |
| [0009](adr/0009-work-item-service-id-plus-aliases.md) Service id plus Aliases | Accepted | WI-1, WI-2, WI-6, WI-7 |
| [0010](adr/0010-handoff-format-fixed-fields-markdown.md) Fixed fields | Accepted; fields become entry types under 0015 | ENT-1, ENT-2, PICK-6, C-5 |
| [0011](adr/0011-work-item-status-open-done.md) Open / Done | Accepted; amended by 0022 for tracker items | LIFE-*, PICK-2, PUB-7 |
| [0012](adr/0012-build-new-handoff-service.md) Build new | Accepted | C-6, OI-10 |
| [0013](adr/0013-hosting-central-in-ness-cloud.md) Host in Ness cloud | **Proposed** | C-1, §2.3, OI-1 |
| [0014](adr/0014-anyone-creates-projects-owners-manage-members.md) Owners manage members | Accepted; Purge restore added by 0020 | PROJ-1, PROJ-4, PROJ-6 |
| [0015](adr/0015-typed-append-only-entries.md) Typed, append-only entries | Proposed | ENT-*, STATE-* |
| [0016](adr/0016-private-draft-publish-at-checkpoints.md) Draft, publish at checkpoints | Proposed | ENT-4, PUB-*, PICK-8 |
| [0017](adr/0017-bind-each-chat-to-one-work-item-on-the-server.md) Server-side session binding | Proposed | WI-3, WI-4, WI-5, WI-9 |
| [0018](adr/0018-notice-first-content-on-pick-up.md) Notice first, content on pick-up | Proposed | PICK-* |
| [0019](adr/0019-access-from-entra-groups-and-approved-ai-tools.md) Entra groups and approved AI tools | Proposed | AUTH-*, PROJ-3, PROJ-7 |
| [0020](adr/0020-content-guard-on-write-soft-purge-retention.md) Guard on write, soft Purge, retention | Proposed | GRD-*, PRG-*, RET-1, AUD-* |
| [0021](adr/0021-rules-delivered-by-the-server.md) Rules delivered by the server | Proposed | RULE-* |
| [0022](adr/0022-tracker-issue-is-the-work-item.md) Tracker issue is the Work Item | Proposed | WI-8, LIFE-3 |
