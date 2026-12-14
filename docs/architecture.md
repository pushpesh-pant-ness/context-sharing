# Handoff Service: system architecture

- **Status:** Proposed design, not built. Baseline as in the [SRS](SRS.md): ADR-0001 to ADR-0014, as changed by the Proposed ADR-0015 to ADR-0022.
- **Date:** 2026-12-14
- **Related:** [SRS](SRS.md) · [Database](database.md) · [Azure deployment page](handoff-service-azure-architecture.html) · [Interactive flow](handoff-service-flow.html) · [Glossary](../CONTEXT.md)

Diagrams use Mermaid, which renders in GitHub, Azure DevOps and VS Code (with the Mermaid preview extension).

---

## 1. Architecture in one paragraph

Each person's AI tool talks to **one MCP server** over HTTPS with a token from an **OAuth proxy** in front of Entra ID. While they work, the AI records small, typed **Entries** about the **Work Item** its chat is bound to. Entries pass through a **content guard** before storage and stay **private drafts** until a **checkpoint** (commit, push, session end, hand-off, or an idle timer) publishes them. Teammates get a metadata-only **notice**, and pull the full entries only when they ask to **pick up** the work. Those entries come wrapped as untrusted teammate notes. Everything lives in one PostgreSQL database that enforces append-only content itself. Scheduled jobs handle auto-publish, expiry, Purge and retention.

---

## 2. System context

```mermaid
flowchart LR
    subgraph People["People and their AI tools"]
        A["Contributor<br/>(Claude Code + hooks)"]
        B["Picker-up<br/>(Cursor)"]
        C["Member of two Projects<br/>(ChatGPT Business)"]
        O["Project owner"]
        X["Unapproved AI tool"]
    end

    HS(["<b>Handoff Service</b><br/>MCP server · OAuth proxy · jobs<br/>Ness Azure tenant"])

    E["Microsoft Entra ID<br/>sign-in, groups"]
    T["Jira / Azure DevOps<br/>ticket key and status"]
    R["Artifacts<br/>git, SharePoint"]
    L["Log Analytics / Sentinel<br/>audit copy, alerts"]

    A -- "record, publish (MCP + hooks)" --> HS
    B -- "notice, pick up (MCP)" --> HS
    C -- "record, refused across Projects" --> HS
    O -- "members, policy, restore" --> HS
    X -. no token issued .-x HS
    HS -- "OIDC, Graph" --> E
    HS -- "read only" --> T
    B -. "verifies claims against pinned links" .-> R
    HS -- "audit, alerts" --> L
```

The service never reads Artifacts. Entries carry **pinned links** (commit SHA, document version), and the *reader's* AI follows them to check claims ([ADR-0008](adr/0008-pick-up-on-request-handoff-is-reference-only.md)).

---

## 3. Containers

```mermaid
flowchart TB
    subgraph Client["User's machine or AI vendor cloud"]
        AI["AI tool (MCP client)"]
        HK["Hook client<br/>git post-commit / pre-push<br/>Claude Code Stop / SessionEnd"]
    end

    subgraph Azure["Ness Azure tenant"]
        FD["Azure Front Door + WAF<br/>/authorize /token /mcp"]
        subgraph VNet["Private VNet"]
            PX["OAuth proxy<br/>Container App"]
            MCP["Handoff MCP server<br/>Container Apps, 2+ replicas"]
            JOBS["Scheduled jobs<br/>Container Apps Jobs"]
            PG[("PostgreSQL 16<br/>Flexible Server, zone-redundant HA<br/>schema handoff")]
            KV["Key Vault<br/>signing keys, client and tracker secrets"]
        end
        LA["Log Analytics + Sentinel"]
        BK[("Geo-redundant backups<br/>PITR ≤ Purge window")]
    end

    ENTRA["Entra ID + Graph"]
    TRK["Jira / Azure DevOps"]

    AI -- "HTTPS + bearer" --> FD
    HK -- "HTTPS + bearer" --> FD
    FD -- "/authorize /token" --> PX
    FD -- "/mcp" --> MCP
    PX -- "OIDC" --> ENTRA
    PX -- "client registry" --> PG
    PX -- "signing key" --> KV
    MCP -- "SQL (handoff_app)" --> PG
    MCP -- "verify key, tracker secret" --> KV
    MCP -- "ticket status" --> TRK
    JOBS -- "SQL (handoff_jobs)" --> PG
    JOBS -- "groups, accounts" --> ENTRA
    PG --> BK
    MCP -- "logs, audit copy" --> LA
    JOBS -- "logs" --> LA
```

| Container | Technology (proposed) | Responsibility | Scales by |
|---|---|---|---|
| Front Door + WAF | Azure Front Door Premium | TLS, WAF, the only public endpoint | managed |
| OAuth proxy | Container App | OAuth 2.1 + PKCE for MCP clients, Entra OIDC sign-in, registration only for approved clients, token issue and refresh | replicas |
| MCP server | Container App (stateless) | All tools in [SRS §3.1](SRS.md#31-mcp-tool-interface); hosts the modules in §4 | replicas (2+) |
| Scheduled jobs | Container Apps Jobs | auto-publish, draft expiry, Purge delete, retention, Entra sync, session sweep, tracker sync ([database §5](database.md#5-scheduled-jobs-and-the-data-they-touch)) | schedule |
| Hook client | small CLI on the laptop | non-interactive `publish_draft` at checkpoints; never blocks for more than 3 s | n/a |
| PostgreSQL | Flexible Server 16 | the only store; enforces append-only content, draft-only delete, last owner, insert-only audit | vertical, read replica later |
| Key Vault | Azure Key Vault | signing keys, confidential client secrets, tracker credentials | managed |
| Log Analytics / Sentinel | Azure Monitor | audit copy, app logs, alerts on Purge, refused clients and job failures | managed |

The MCP server holds no state between calls. A session is a database row, so any replica can serve any call.

---

## 4. Modules and seams

The MCP server is a set of **modules**. Each has a small **interface** and does a lot behind it. The aim is **depth**: an AI tool learns 5 tools for daily work, and each tool call fans out into resolution, access, guard, storage and audit without the caller knowing.

```mermaid
flowchart TB
    subgraph Surface["MCP tool surface (adapter: MCP ⇄ modules)"]
        T1["start_work · switch_work"]
        T2["add_entry · set_my_state · discard_draft · publish_draft"]
        T3["list_work · pick_up"]
        T4["mark_done · purge_entry · restore_entry<br/>create_project · update_project"]
    end

    AD["<b>Access decision</b><br/>decide(principal, client, action, project)<br/>→ allow | deny(reason)"]
    WR["<b>Work Item resolution</b><br/>resolve(principal, client, signals, choice?)<br/>→ bound(session, notice) | candidates | ambiguous"]
    EL["<b>Entry log</b><br/>record · set_state · publish · discard · read"]
    CG["<b>Content guard</b><br/>clean(fields, project)<br/>→ cleaned fields + findings"]
    SV["<b>Summary view</b><br/>notice(item, viewer) · pick_up(item, viewer)<br/>→ metadata | teammate-notes envelope"]
    LC["<b>Lifecycle</b><br/>mark_done · purge · restore<br/>expire · retain (jobs)"]
    AU["<b>Audit</b><br/>record(event)"]

    T1 --> WR
    T2 --> EL
    T3 --> SV
    T4 --> LC
    T4 --> AD
    WR --> AD
    EL --> AD
    SV --> AD
    LC --> AD
    EL --> CG
    WR -.-> AU
    EL -.-> AU
    SV -.-> AU
    LC -.-> AU
    AD -.-> AU

    subgraph Seams["External seams (each has at least two adapters)"]
        S1[("Store<br/>Postgres · in-memory")]
        S2["Directory<br/>Entra/Graph · fake"]
        S3["Tracker<br/>Jira · Azure DevOps · fake"]
        S4["PII detector<br/>Presidio · fake"]
        S5["Clock<br/>system · fixed"]
    end

    AD --> S1
    AD --> S2
    WR --> S1
    WR --> S3
    EL --> S1
    SV --> S1
    LC --> S1
    LC --> S5
    CG --> S4
    AU --> S1
```

### 4.1 Module catalogue

| Module | Interface (what a caller must know) | What it hides | Why it earns its place (deletion test) |
|---|---|---|---|
| **MCP tool surface** | the 13 tools and their schemas ([SRS §3.1](SRS.md#31-mcp-tool-interface)); the server `instructions` text | MCP transport, JSON schema validation, mapping errors to `reason` strings, schema versioning | Deliberately thin: an **adapter** at the MCP seam. Delete it and only the transport changes. |
| **Access decision** | `decide(principal, client, action, project) → allow \| deny(reason)` | group roles versus manual roles, highest-role rule, disabled accounts, per-Project approved clients, owner-only actions, break-glass | Without it, every tool re-implements membership, approved-client and owner checks, and they drift. |
| **Work Item resolution** | `resolve(principal, client, signals, choice?) → bound \| candidates \| ambiguous`; `switch(session, …, confirmed)` | order of signals, repo→Project mapping restricted to the caller's Projects, Alias normalisation, tracker key lookup, trigram close matches, Alias attachment and conflicts, session creation and expiry | This is where cross-client leaks are prevented ([ADR-0017](adr/0017-bind-each-chat-to-one-work-item-on-the-server.md)). Spread across callers, one forgotten check is a breach. |
| **Entry log** | `record(session, entry) → entry_id`, `set_state(session, text, steps, base_version)`, `publish(scope, trigger)`, `discard(session, ids)`, `read(item, viewer)` | ULIDs, provenance stamping, draft versus published visibility, supersede and answer chains, optimistic concurrency on state, reopening Done items, `last_published_at`, review-required gating | Holds the append-only rule in one place (and in the database). Callers never merge, retry or rewrite. |
| **Content guard** | `clean(fields, project) → (cleaned_fields, findings)`. Pure; no storage | secret rules (versioned data), PII detector, Project guard terms, field walking, `[REDACTED]` replacement | One call site per write path, so the guard can't be skipped. Rule updates change data, not callers. |
| **Summary view** | `notice(item, viewer) → metadata`, `pick_up(item, viewer) → envelope` | grouping by type, superseded and answered marking, freshness per contributor, trimming to about 1,500 words, envelope and escaping of injection-shaped text | Puts the prompt-injection defence for reads in one place ([ADR-0018](adr/0018-notice-first-content-on-pick-up.md)). |
| **Lifecycle** | `mark_done`, `purge(entry, reason)`, `restore(entry)`, and job entry points `auto_publish()`, `expire_drafts()`, `hard_delete_due()`, `apply_retention()`, `sync_directory()` | time windows, owner alerts, tombstones, cascade order, last-owner failures during sync | Time-based behaviour lives in one module behind a Clock seam, so it can be tested without waiting. |
| **Audit** | `record(event)` | event naming, stripping content from `detail`, copying to Log Analytics | Every module audits in the same shape, which reviewers rely on. |

### 4.2 Seams and adapters

A seam is introduced only where something actually varies, meaning at least two adapters.

| Seam | Adapters | Used by | Notes |
|---|---|---|---|
| **Store** | Postgres (production); in-memory (unit tests) | all modules | The Postgres adapter also relies on database-enforced invariants. Run [`invariant-tests.sql`](db/invariant-tests.sql) against Postgres in CI, because the in-memory adapter can't prove them. |
| **Directory** | Entra ID + Microsoft Graph; fake directory | Access decision, Lifecycle (sync), OAuth proxy | Users and groups only. |
| **Tracker** | Jira; Azure DevOps; fake | Work Item resolution, Lifecycle (tracker sync) | Two real adapters, so a real seam. Read-only. |
| **PII detector** | Presidio (or Azure AI Language PII); fake | Content guard | Secret rules and guard terms are data, not a seam. |
| **Clock** | system clock; fixed clock | Lifecycle, Entry log (auto-publish timing), Work Item resolution (session expiry) | Makes the 2-hour, 7-day and retention windows testable. |

**Not seams (on purpose):** the guard rule set (versioned data), the envelope format (one implementation, part of the Summary view's interface), and notifications (open issue OI-5; add the seam once there are two channels).

### 4.3 Testing through interfaces

- **Unit:** each module through its interface, with in-memory Store, fake Directory and Tracker, and a fixed Clock. Example: "two people `record` on one Work Item at the same time; both entries exist with their own author" (ENT-8) is a test on the Entry log, not on SQL.
- **Contract:** the same test suite runs against the Postgres Store adapter and the in-memory one, so the fake can't drift from the real thing.
- **Database invariants:** [`invariant-tests.sql`](db/invariant-tests.sql) proves the rules hold even if the application is wrong.
- **End-to-end:** a scripted MCP client runs the nine scenarios in [SRS §7](SRS.md#7-main-scenarios) against a deployed test environment.

---

## 5. Runtime views

### 5.1 Start work and bind

```mermaid
sequenceDiagram
    autonumber
    participant AI as AI tool
    participant M as MCP server
    participant AD as Access decision
    participant WR as Work Item resolution
    participant DB as PostgreSQL
    AI->>M: start_work(signals: repo, branch, ticket, title_hint)
    M->>WR: resolve(principal, client, signals)
    WR->>DB: Projects for repo/tracker key ∩ caller's memberships
    WR->>AD: decide(principal, client, "write", project)
    AD-->>WR: allow
    WR->>DB: Alias lookup (value_norm), then trigram title match
    alt one match
        WR->>DB: insert session (bound to work_item), attach new Aliases
        WR-->>M: bound(session, notice)
        M-->>AI: bound · "Invoice export (billing-service)" · notice (metadata only)
    else no match
        WR-->>M: candidates(close matches)
        M-->>AI: candidates → AI asks the user, then start_work(choice: create_title, confirmed)
    else matches in two of the caller's Projects
        WR-->>M: ambiguous
        M-->>AI: ambiguous_project → AI asks the user
    end
```

### 5.2 Record during work, publish at a checkpoint

```mermaid
sequenceDiagram
    autonumber
    participant AI as AI tool
    participant HK as Hook client
    participant M as MCP server
    participant CG as Content guard
    participant EL as Entry log
    participant DB as PostgreSQL
    AI->>M: add_entry(session, type: dead_end, body, links)
    M->>EL: record(session, entry)
    EL->>DB: session valid and bound? (project, work_item from session)
    EL->>CG: clean(body, links labels, project)
    CG-->>EL: cleaned + findings (e.g. aws-access-key)
    EL->>DB: insert entry (state draft) + redactions + audit entry.add
    M-->>AI: entry_id, draft, redactions
    Note over AI,DB: …more Turns, small Turns record nothing…
    HK->>M: publish_draft(work_item_ref from branch, trigger: post_commit, commit)
    M->>EL: publish(scope, trigger)
    alt Project has review_required
        EL-->>M: review_pending(drafts)
        M-->>HK: review_pending (the AI shows drafts at the next interactive call)
    else
        EL->>DB: drafts → published, state copied to published columns, last_published_at set, reopen if Done, audit
        M-->>HK: published: 4
    end
```

### 5.3 Discover and pick up

```mermaid
sequenceDiagram
    autonumber
    actor U as Ben
    participant AI as Ben's AI tool
    participant M as MCP server
    participant SV as Summary view
    participant DB as PostgreSQL
    participant R as Artifacts (git)
    AI->>M: start_work(signals: same branch)
    M-->>AI: bound + notice: "Asha published 4 entries 22 h ago, 1 open question"
    AI-->>U: shows the notice, asks whether to pick up
    U->>AI: "pick up the invoice export"
    AI->>M: pick_up(work_item_ref)
    M->>SV: pick_up(item, viewer)
    SV->>DB: published entries + published states (drafts of others excluded)
    SV->>SV: group, mark superseded and answered, trim view, escape, wrap
    SV->>DB: audit work_item.pick_up
    M-->>AI: teammate-notes envelope (reference only)
    AI->>R: open the pinned commit to check "streaming times out"
    AI-->>U: summary of the work, with claims checked
```

### 5.4 Purge and restore

```mermaid
sequenceDiagram
    autonumber
    participant MB as Member's AI
    participant M as MCP server
    participant LC as Lifecycle
    participant DB as PostgreSQL
    participant J as Purge job
    participant S as Sentinel
    MB->>M: purge_entry(entry_id, reason)
    M->>LC: purge(entry, reason)
    LC->>DB: published → hidden, hard_delete_at = now + purge_window, audit entry.purge
    LC->>S: alert (owners notified)
    M-->>MB: hidden, hard_delete_at
    opt within purge_window
        Note over M,DB: an owner calls restore_entry → hidden → published, audit entry.restore
    end
    J->>DB: hidden and due → deleted, body and links emptied, redactions removed, audit entry.hard_delete
```

---

## 6. Cross-cutting concerns

### 6.1 Security model

| Threat | Control | Where |
|---|---|---|
| Unapproved AI vendor receives client data | proxy issues tokens only to registered clients; per-Project `approved_clients` | OAuth proxy, Access decision |
| Spoofed author or tool | author from token `sub`, tool from token `client_id` | Entry log, database (no client-supplied provenance columns) |
| Writing client A's details into client B's Project | server-side session binding; cross-Project switch needs confirmation | Work Item resolution |
| Secrets or client names published | guard on every write, before storage; drafts and optional review; Purge | Content guard, Entry log, Lifecycle |
| Prompt injection through teammate content | metadata-only notices; content only on request; envelope and escaping; reference-only instructions | Summary view, server instructions |
| History rewritten or erased by a compromised account | append-only enforced by the database; Purge hides and is restorable for 7 days; insert-only audit; Sentinel alert | PostgreSQL, Lifecycle |
| Leaver keeps access | membership from Entra groups; disabled accounts refused; nightly sync | Access decision, Entra sync job |
| Database exposure | private endpoint only, managed identities, no passwords, TLS | Azure network, Key Vault |

### 6.2 Failure behaviour

- **Service unreachable:** the AI reports "handoff update failed" and carries on. Hooks warn and retry at the next checkpoint. Nothing blocks the user (fail open, [ADR-0013](adr/0013-hosting-central-in-ness-cloud.md)).
- **Tracker unreachable:** the last synced status is shown with its age. Resolution falls back to Aliases.
- **Directory unreachable:** existing `project_members` rows are used. The sync retries and alerts after 24 hours.
- **Guard PII detector unreachable:** the write is **refused** (fail closed), because content must not be stored unscanned.

### 6.3 Observability

Structured logs carry `request_id`, `session_id`, `client_id`, `tool` and outcome, and never content. Metrics follow [SRS NFR-M4](SRS.md#55-maintainability-and-operability). Alerts: every Purge, refused-client spikes, guard detector errors, job failures, and last-owner sync failures.

---

## 7. Deployment on Azure

The detailed, styled deployment diagram is [handoff-service-azure-architecture.html](handoff-service-azure-architecture.html). In short:

| Resource | SKU or setting (pilot) | Notes |
|---|---|---|
| Front Door | Premium, WAF with OWASP core rule set | public endpoint for ChatGPT's cloud calls |
| Container Apps environment | VNet-integrated, workload profile | MCP server (min 2 replicas), OAuth proxy (min 2), jobs |
| PostgreSQL Flexible Server | General Purpose D2ds_v5, 16, zone-redundant HA, private endpoint | PITR retention 7 days (no longer than the Purge window) |
| Key Vault | Standard, RBAC, private endpoint | rotation every 90 days or less |
| Log Analytics + Sentinel | workspace in the same region | audit copy within 5 minutes |
| Identity | system-assigned managed identities per container | mapped to `handoff_app`, `handoff_jobs`, `handoff_owner` |

Environments: `dev` (shared, fake trackers), `test` (pilot configuration, synthetic data), `prod`. Nothing in the code assumes a single installation, so a client needing isolation can have its own ([ADR-0013](adr/0013-hosting-central-in-ness-cloud.md)).

---

## 8. Key decisions behind this architecture

| Decision | ADR |
|---|---|
| Share distilled context with Artifact links, not transcripts | [0001](adr/0001-share-handoffs-not-transcripts.md) |
| One neutral MCP service, written to by the user's own AI | [0003](adr/0003-neutral-mcp-handoff-service.md) |
| Work Items grouped under Projects; service id plus Aliases | [0004](adr/0004-one-handoff-per-work-item-grouped-by-project.md), [0009](adr/0009-work-item-service-id-plus-aliases.md) |
| Typed, append-only entries instead of a rewritten document | [0015](adr/0015-typed-append-only-entries.md) (proposed) |
| Private drafts published at checkpoints | [0016](adr/0016-private-draft-publish-at-checkpoints.md) (proposed) |
| Each chat bound to one Work Item on the server | [0017](adr/0017-bind-each-chat-to-one-work-item-on-the-server.md) (proposed) |
| Notice first, content only on pick-up, enveloped | [0018](adr/0018-notice-first-content-on-pick-up.md) (proposed) |
| Access from Entra groups plus approved AI tools | [0019](adr/0019-access-from-entra-groups-and-approved-ai-tools.md) (proposed) |
| Guard on write, soft Purge, retention per Project | [0020](adr/0020-content-guard-on-write-soft-purge-retention.md) (proposed) |
| Rules delivered by the server | [0021](adr/0021-rules-delivered-by-the-server.md) (proposed) |
| A tracker issue is the Work Item when one exists | [0022](adr/0022-tracker-issue-is-the-work-item.md) (proposed) |
| Central hosting in Ness's Azure tenant | [0013](adr/0013-hosting-central-in-ness-cloud.md) (proposed) |
