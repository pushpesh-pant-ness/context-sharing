# Handoff Service: database structure

- **Status:** Proposed design, not built. Depends on the Proposed ADRs 0015–0022.
- **Date:** 2026-12-14
- **Engine:** PostgreSQL 16 (Azure Database for PostgreSQL Flexible Server, see [ADR-0013](adr/0013-hosting-central-in-ness-cloud.md))
- **DDL:** [`db/roles.sql`](db/roles.sql), [`db/schema.sql`](db/schema.sql)
- **Tests:** [`db/invariant-tests.sql`](db/invariant-tests.sql). 23 checks were last run on 2026-12-14 against `postgres:16`, and all passed.

Everything the service keeps lives in one database, in schema `handoff`. Code, documents and tickets are never stored. Entries link to them instead ([ADR-0001](adr/0001-share-handoffs-not-transcripts.md)).

---

## 1. Entity-relationship diagram

```mermaid
erDiagram
    users ||--o{ project_members : "is member"
    users ||--o{ sessions : opens
    users ||--o{ entries : authors
    users ||--o{ contributor_state : "has state"
    oauth_clients ||--o{ approved_clients : "allowed in"
    oauth_clients ||--o{ sessions : "used by"
    oauth_clients ||--o{ entries : "written with"
    trackers ||--o{ project_sources : "tracker projects"
    trackers ||--o{ work_items : "ticket of"

    projects ||--|{ project_members : has
    projects ||--o{ project_groups : "granted to"
    projects ||--o{ approved_clients : allows
    projects ||--o{ project_sources : "mapped from"
    projects ||--o{ guard_terms : redacts
    projects ||--o| retention_rules : "kept by"
    projects ||--o{ work_items : groups

    work_items ||--o{ aliases : "known as"
    work_items ||--o{ sessions : "bound by"
    work_items ||--o{ entries : records
    work_items ||--o{ contributor_state : "state per person"

    sessions ||--o{ entries : "came from"
    entries ||--o| entries : supersedes
    entries ||--o{ entries : answers
    entries ||--o{ redactions : "cleaned by"
    contributor_state ||--o{ redactions : "cleaned by"

    users {
        uuid user_id PK "Entra oid"
        uuid tenant_id
        text display_name
        bool account_enabled
        bool is_service_admin
    }
    oauth_clients {
        text client_id PK "e.g. claude-code"
        text display_name
        text_array redirect_uris
        text secret_ref "Key Vault name"
        text status "approved | suspended"
    }
    trackers {
        uuid tracker_id PK
        text kind "jira | azure_devops"
        text base_url
        text credential_ref "Key Vault name"
    }
    projects {
        uuid project_id PK
        text slug UK
        text name
        bool review_required
        interval auto_publish_after
        timestamptz archived_at
    }
    project_groups {
        uuid project_id PK,FK
        uuid entra_group_id PK
        text role "member | owner"
    }
    project_members {
        uuid project_id PK,FK
        uuid user_id PK,FK
        text source PK "entra_group | manual"
        text role "member | owner"
    }
    approved_clients {
        uuid project_id PK,FK
        text client_id PK,FK
    }
    project_sources {
        uuid source_id PK
        uuid project_id FK
        text kind "repo | tracker_project"
        text value
    }
    guard_terms {
        uuid term_id PK
        uuid project_id FK
        text term
    }
    retention_rules {
        uuid project_id PK,FK
        date engagement_end
        interval keep_after_end
        interval draft_ttl
        interval purge_window
    }
    work_items {
        uuid work_item_id PK
        uuid project_id FK
        text title
        text status "open | done"
        text status_source "service | tracker"
        uuid tracker_id FK
        text ticket_key
        timestamptz last_published_at
    }
    aliases {
        uuid alias_id PK
        uuid project_id FK
        uuid work_item_id FK
        text kind "ticket | branch | pr | title | other"
        text value
        text value_norm "unique per project"
    }
    sessions {
        uuid session_id PK
        uuid user_id FK
        text client_id FK
        uuid project_id FK
        uuid work_item_id FK
        timestamptz expires_at
        timestamptz ended_at
    }
    contributor_state {
        uuid work_item_id PK,FK
        uuid user_id PK,FK
        text current_state "draft"
        jsonb next_steps "draft"
        int version
        text published_state
        jsonb published_next_steps
        int published_version
    }
    entries {
        char26 entry_id PK "ULID"
        uuid project_id FK
        uuid work_item_id FK
        text type
        jsonb body
        jsonb links
        char26 supersedes_id FK
        char26 answers_id FK
        uuid author_id FK
        text client_id FK
        uuid session_id FK
        text state "draft | published | hidden | deleted"
        text publish_trigger
        timestamptz hard_delete_at
    }
    redactions {
        bigint redaction_id PK
        char26 entry_id FK
        text detector "secret | pii | client_name"
        text rule_id
        text field_path
    }
    audit_events {
        bigint event_id PK
        timestamptz occurred_at
        text actor_kind
        uuid actor_user_id
        text action "e.g. entry.purge"
        uuid project_id "no FK"
        char26 entry_id "no FK"
        jsonb detail "never content"
    }
```

`audit_events` has no foreign keys on purpose, so it is drawn on its own. It must outlive the Projects, Work Items and entries it describes.

---

## 2. Tables

Columns marked **service** are set by the Handoff Service from the token, session or clock. They are never taken from the AI's text. Full types and constraints are in [`schema.sql`](db/schema.sql).

### 2.1 Identity and AI tools

| Table | Purpose | Key rules |
|---|---|---|
| `users` | Minimal cache of Entra ID people: object id, tenant, display name, enabled flag, service-admin flag. | Filled on sign-in and by the nightly sync. Rows are never deleted. A disabled account is refused by the Access decision, and an erasure request pseudonymises `display_name`. No email or profile is stored. |
| `oauth_clients` | Organisation-wide registry of AI tools the OAuth proxy may issue tokens to (Claude Code, Cursor, ChatGPT connector, …). | The `tool` recorded on entries comes from here, never from the name a client reports about itself. `secret_ref` names a Key Vault secret and is NULL for public PKCE clients. `suspended` stops new tokens. |
| `trackers` | Jira or Azure DevOps instances the service may read. | It reads only the ticket key, title and status. Credentials live in Key Vault (`credential_ref`). |

### 2.2 Projects, membership and policy

| Table | Purpose | Key rules |
|---|---|---|
| `projects` | A group of Work Items, usually one product, service or repo. | `slug` is unique. A trigram index on `name` lets creation warn about near-duplicates ([ADR-0014](adr/0014-anyone-creates-projects-owners-manage-members.md)). Per-Project policy: `review_required`, `auto_publish_after` (5 min–24 h, default 2 h). A new Project must get its first owner in the same transaction (deferred trigger). |
| `project_groups` | Entra groups that grant `member` or `owner` on a Project. | The source of truth for group-based access ([ADR-0019](adr/0019-access-from-entra-groups-and-approved-ai-tools.md)). |
| `project_members` | Effective membership: one row per (Project, person, source). | `source = entra_group` rows belong to the sync job, and `manual` rows belong to owners. A person's role is the highest across their rows. **At least one owner** per Project is enforced by a deferred constraint trigger, so swapping owners in one transaction works. |
| `approved_clients` | The AI tools allowed for this Project. | A tool approved organisation-wide is still refused for a Project that doesn't list it. New Projects start with every currently approved client, and owners can narrow the list. |
| `project_sources` | Signals that map to a Project: a repo (`github.com/ness/billing-service`) or a tracker project key (`PROJ`). | **Not** globally unique. Resolution only considers Projects the caller belongs to, so one Project can't claim another's repo. If a signal matches two of the caller's Projects, the AI asks the user. |
| `guard_terms` | Client names and other words the content guard redacts in this Project. | Unique per Project, case-insensitively. |
| `retention_rules` | `engagement_end`, `keep_after_end` (default 6 months), `draft_ttl` (default 7 days), `purge_window` (default 7 days). | One row per Project. The defaults are proposals to confirm with the DPO. |

### 2.3 Work Items and session binding

| Table | Purpose | Key rules |
|---|---|---|
| `work_items` | One piece of work: a task, ticket, feature or branch. | `status` is `open` or `done`, and `done_at` is set exactly when Done. When `status_source = tracker`, status mirrors the ticket ([ADR-0022](adr/0022-tracker-issue-is-the-work-item.md)). `(tracker_id, ticket_key)` is unique per Project. `last_published_at` drives the "last updated N days ago" display. A trigram index on `title` supports close-match offers. |
| `aliases` | Other names: ticket key, branch, PR, alternative title. | `value_norm = lower(btrim(value))` is **unique per Project**, so an Alias belongs to exactly one Work Item ([ADR-0009](adr/0009-work-item-service-id-plus-aliases.md)). A composite foreign key keeps `aliases.project_id` equal to its Work Item's Project. |
| `sessions` | One chat bound to one Work Item ([ADR-0017](adr/0017-bind-each-chat-to-one-work-item-on-the-server.md)). | Every write carries a `session_id`, and the Project and Work Item come from this row. A switch ends the old session (`end_reason = switched`) and links the new one (`switched_from`). `expires_at` follows the token. |

### 2.4 Content

| Table | Purpose | Key rules |
|---|---|---|
| `contributor_state` | Each person's **Current state** and **Next steps** on a Work Item: the only rewritable content ([ADR-0015](adr/0015-typed-append-only-entries.md)). | The draft columns hold the author's latest text, with optimistic concurrency on `version` (update `WHERE version = $base`). `publish_draft` copies them to the `published_*` columns, which are what teammates see. Current state is limited to 800 characters, and Next steps to 10 items. |
| `entries` | The unit of sharing: one decision, dead end, finished step, question, answer, note or link. | See 2.5 and 3. **Append-only**: content and provenance are immutable, enforced by a trigger and by column grants. ULID primary key, so entries sort by time. |
| `redactions` | Which guard rule fired, on which entry or state, and in which field. | **Never stores the matched text.** Points at exactly one entry or one contributor state. |

### 2.5 Entry body by type

`body` is a JSON object. The database checks that the required keys are present. The application checks the word limit (about 120 words per entry) and the Markdown.

| `type` | Required `body` keys | Optional keys | Reference columns |
|---|---|---|---|
| `decision` | `what`, `why` | `rejected` (list) | `supersedes_id` to replace an earlier decision |
| `dead_end` | `what`, `why` | `conditions` | `supersedes_id` |
| `done` | `what` | | `supersedes_id` |
| `question` | `text` | | `supersedes_id` |
| `answer` | `text` | | `answers_id` is **required** and points at the question |
| `note` | `text` | | `supersedes_id` |
| `link` | none (`links` must have at least one item) | `label` | `supersedes_id` |

`links` is a list of `{label, url, pinned_ref}` for every type, with at most 10 items. `pinned_ref` is a commit SHA or document version, so claims can be checked later.

`supersedes_id` and `answers_id` must point at an entry **on the same Work Item**. This is enforced by composite foreign keys on `(entry_id, work_item_id)`. A question counts as answered when a published `answer` points at it. Nothing about the question is rewritten.

### 2.6 Audit

| Table | Purpose | Key rules |
|---|---|---|
| `audit_events` | Who did what, when, with which AI tool: reads, writes, publishes, purges, restores, membership changes, refused access, job deletions. | **Insert-only** for every role except the owner (trigger plus grants). No foreign keys, so it survives the deletion of what it describes. `detail` holds ids and counts, never content. Copied to Log Analytics; see [architecture](architecture.md#7-deployment-on-azure). |

Action names follow `noun.verb`: `session.bind`, `session.switch`, `entry.add`, `entry.publish`, `entry.discard`, `work_item.pick_up`, `work_item.done`, `work_item.reopen`, `entry.purge`, `entry.restore`, `entry.hard_delete`, `draft.expire`, `member.add`, `member.remove`, `access.deny`, `project.retention_delete`.

---

## 3. Entry lifecycle

```mermaid
stateDiagram-v2
    [*] --> draft : add_entry (guard runs before insert)
    draft --> [*] : discard_draft, or draft_ttl expiry (row deleted)
    draft --> published : publish_draft (hook, hand-off, auto timer, review)
    published --> hidden : purge_entry (any member)
    hidden --> published : restore_entry (owner or service admin, within purge_window)
    hidden --> deleted : Purge job after hard_delete_at (body and links emptied)
    deleted --> [*] : row kept as a tombstone, removed only by retention
```

| Transition | Who | Enforced by |
|---|---|---|
| insert as `draft` | `handoff_app` | `INSERT` grant. The content guard has already run, so no unredacted secret is ever stored, not even in a draft or a backup |
| delete a `draft` | `handoff_app` (discard), `handoff_jobs` (expiry) | `entries_guard` trigger: only drafts can be deleted, except by jobs, the owner and cascades |
| `draft → published` | `handoff_app` | column grant on `state`, `published_at`, `publish_trigger`, `published_commit`. The trigger allows only forward moves |
| `published → hidden` | `handoff_app` | column grant on the `hidden_*` columns. Check: `hard_delete_at > hidden_at` |
| `hidden → published` | `handoff_app` | the Access decision allows only owners and service admins to restore |
| `hidden → deleted` | `handoff_jobs` only | `body` and `links` can be changed only by `handoff_jobs`, only on this transition, and only to empty (check constraint) |
| anything else | nobody | `entries_guard` raises `check_violation` |

Contributor state has no lifecycle beyond draft and published columns. Questions about purging a contributor's published state are in [SRS §9](SRS.md#9-open-issues).

---

## 4. Roles and privileges

| Role | Mapped to (Azure) | Can | Cannot |
|---|---|---|---|
| `handoff_owner` | migration pipeline identity | everything; owns the schema | (used only for migrations) |
| `handoff_app` | MCP server Container App managed identity | read all tables; insert entries, sessions, Work Items, Aliases, state, audit; move an entry's state; manage manual members, groups, approved clients, sources, guard terms, retention | change entry `body` or `links`; delete a non-draft entry; update or delete audit rows; delete Projects |
| `handoff_jobs` | Container Apps Jobs managed identity | everything `handoff_app` can, plus empty the content of hidden entries, delete Projects (retention) and sessions, maintain `oauth_clients` and `trackers` | update or delete audit rows |

No role logs in with a password in Azure. [`roles.sql`](db/roles.sql) shows how to create the roles as Entra principals.

**Row-level access** (members only, drafts visible only to their author) is decided by the Access decision module in the application ([architecture §4](architecture.md#4-modules-and-seams)), not by Postgres row-level security. RLS keyed on a `SET LOCAL handoff.user_id` is possible extra protection later. Its cost is a second copy of the access rules.

---

## 5. Scheduled jobs and the data they touch

| Job | Schedule | Reads | Writes |
|---|---|---|---|
| Auto-publish | every 5 min | `entries` (drafts), `projects.auto_publish_after`, `sessions.last_seen_at` | `entries.state → published` (trigger `auto`), `contributor_state.published_*`, `work_items.last_published_at`, `audit_events` |
| Draft expiry | hourly | drafts older than `retention_rules.draft_ttl` | deletes the drafts; `audit_events` (`draft.expire`, with a count only) |
| Purge delete | hourly | `entries` where `state = hidden AND hard_delete_at <= now()` | `state → deleted`, empties `body` and `links`, deletes `redactions` rows; `audit_events` |
| Retention | daily | `retention_rules` where `engagement_end + keep_after_end <= today` | deletes the Project, which cascades to everything except `users`, `audit_events`, `oauth_clients` and `trackers`; `audit_events` |
| Entra sync | nightly | Entra groups in `project_groups`, Microsoft Graph | `users`, `project_members` rows with `source = entra_group`. If a sync would remove a Project's last owner, the transaction fails and alerts the service admin (break-glass, [ADR-0014](adr/0014-anyone-creates-projects-owners-manage-members.md)) |
| Session sweep | hourly | `sessions` past `expires_at` | `ended_at`, `end_reason = expired` |
| Tracker sync | on `start_work` / `list_work`, plus nightly | linked `work_items` | `status`, `title`, `tracker_synced_at` |

**Backups**: point-in-time restore, geo-redundant. Backup retention must be **no longer than `purge_window` plus the restore window**, so that purged text ages out of backups. With a 7-day Purge window, set PITR retention to 7 days. This needs confirming with the service owner ([ADR-0013](adr/0013-hosting-central-in-ness-cloud.md)).

---

## 6. Sizing (rough, to be measured in the pilot)

| Item | Assumption | Result |
|---|---|---|
| Entries | 200 active people × 15 entries/day × 220 days | ~660k rows a year, about 1 GB with indexes |
| Audit events | about 10× entries (reads included) | ~7M rows a year. Partition `audit_events` by month once it passes ~10M |
| Hot queries | `start_work` (Alias lookup + notice counts), `pick_up` (entries by Work Item) | served by `aliases_project_value_uq`, `entries_read_idx` and the trigram indexes |

A General Purpose `D2ds_v5` Flexible Server is enough for this volume. Zone-redundant HA is for availability, not capacity.

---

## 7. Changes from the earlier diagrams

The [Azure page](handoff-service-azure-architecture.html) listed 12 table names. This schema keeps all 12 and adds or settles the following:

| Change | Why |
|---|---|
| **Added `users`** | Entries and notices show who wrote them, and disabled accounts must be refused. Only the display name and enabled flag are copied from Entra. |
| **Added `project_groups`** | Membership from Entra groups needs a record of which group grants which role on which Project. |
| **Added `project_sources`** | Resolution has to map a repo or tracker project to a Project before it can look up Aliases. |
| **Added `guard_terms`** | The content guard redacts "each Project's client-name list", which needs somewhere to live. |
| **Added `trackers`** | Work Items keyed by a ticket need to know which tracker the key belongs to. |
| **Content guard runs on every write, before insert** | The flow page ran it at publish. That would put unredacted secrets in draft rows and backups, and the app role can't rewrite content anyway. The guard now runs on `add_entry` and `set_my_state`. |
| **`answer` is its own entry type** | The flow page made a question's status and answer rewritable. That broke append-only. An answer is now a new entry that points at its question. |
| **`contributor_state` has draft and published columns** | Teammates should see a person's state as of their last publish, like their entries, not every intermediate rewrite. |
