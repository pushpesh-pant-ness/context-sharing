-- =============================================================================
-- Handoff Service: database schema
-- Target: PostgreSQL 16 (Azure Database for PostgreSQL Flexible Server)
-- Status: proposed design, not built. See docs/database.md for the rationale.
--
-- Run roles.sql first (as an administrator), then this file as handoff_owner.
--
-- Roles (created by roles.sql, mapped to Entra managed identities):
--   handoff_owner  owns the schema; runs migrations only
--   handoff_app    the MCP server
--   handoff_jobs   scheduled jobs (auto-publish, expiry, Purge delete,
--                  retention, Entra sync)
--
-- Invariants enforced here, not only in the application:
--   * entry content is never rewritten; only its state moves forward
--   * only drafts can be deleted, except by jobs and cascades
--   * a Project always keeps at least one owner
--   * an Alias belongs to exactly one Work Item within a Project
--   * a superseding or answering entry stays on the same Work Item
--   * audit rows are insert-only and survive the data they describe
-- =============================================================================

CREATE EXTENSION IF NOT EXISTS pg_trgm;   -- fuzzy title and Alias matching
-- pgvector is planned for semantic search later; not created in v1.

CREATE SCHEMA IF NOT EXISTS handoff AUTHORIZATION handoff_owner;
SET search_path = handoff, public;

-- -----------------------------------------------------------------------------
-- Identity and AI tools
-- -----------------------------------------------------------------------------

-- Minimal cache of Entra ID users: enough to show names and refuse disabled
-- accounts. Synced nightly and on sign-in. No email, no profile.
CREATE TABLE users (
    user_id          uuid        PRIMARY KEY,            -- Entra object id (oid)
    tenant_id        uuid        NOT NULL,               -- Entra tenant id (tid)
    display_name     text        NOT NULL CHECK (char_length(display_name) BETWEEN 1 AND 200),
    account_enabled  boolean     NOT NULL DEFAULT true,
    is_service_admin boolean     NOT NULL DEFAULT false, -- break-glass role, from an Entra group
    first_seen_at    timestamptz NOT NULL DEFAULT now(),
    last_synced_at   timestamptz NOT NULL DEFAULT now()
);

-- Organisation-wide registry of AI tools the OAuth proxy may issue tokens to.
-- The tool recorded on every entry comes from here, never from the client's
-- self-reported name.
CREATE TABLE oauth_clients (
    client_id      text        PRIMARY KEY CHECK (client_id ~ '^[a-z0-9][a-z0-9-]{1,62}$'),
    display_name   text        NOT NULL,
    redirect_uris  text[]      NOT NULL CHECK (cardinality(redirect_uris) > 0),
    secret_ref     text,                                  -- Key Vault secret name; NULL for public (PKCE) clients
    status         text        NOT NULL DEFAULT 'approved' CHECK (status IN ('approved', 'suspended')),
    registered_by  uuid        REFERENCES users (user_id),
    registered_at  timestamptz NOT NULL DEFAULT now()
);

-- Ticket trackers the service can read (ticket key and status only).
CREATE TABLE trackers (
    tracker_id     uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
    kind           text        NOT NULL CHECK (kind IN ('jira', 'azure_devops')),
    base_url       text        NOT NULL UNIQUE CHECK (base_url ~ '^https://'),
    credential_ref text        NOT NULL,                  -- Key Vault secret name
    created_at     timestamptz NOT NULL DEFAULT now()
);

-- -----------------------------------------------------------------------------
-- Projects, membership and per-Project policy
-- -----------------------------------------------------------------------------

CREATE TABLE projects (
    project_id         uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
    slug               text        NOT NULL CHECK (slug ~ '^[a-z0-9][a-z0-9-]{1,62}$'),
    name               text        NOT NULL CHECK (char_length(name) BETWEEN 1 AND 200),
    review_required    boolean     NOT NULL DEFAULT false,      -- one-screen review before publish
    auto_publish_after interval    NOT NULL DEFAULT '2 hours'
                                   CHECK (auto_publish_after BETWEEN '5 minutes' AND '24 hours'),
    created_by         uuid        NOT NULL REFERENCES users (user_id),
    created_at         timestamptz NOT NULL DEFAULT now(),
    archived_at        timestamptz
);
CREATE UNIQUE INDEX projects_slug_uq ON projects (slug);
CREATE INDEX projects_name_trgm ON projects USING gin (name gin_trgm_ops);  -- warn about near-duplicate Projects

-- Entra groups whose members get access to a Project. The nightly sync turns
-- these into project_members rows with source = 'entra_group'.
CREATE TABLE project_groups (
    project_id     uuid        NOT NULL REFERENCES projects (project_id) ON DELETE CASCADE,
    entra_group_id uuid        NOT NULL,
    role           text        NOT NULL DEFAULT 'member' CHECK (role IN ('member', 'owner')),
    added_by       uuid        NOT NULL REFERENCES users (user_id),
    added_at       timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (project_id, entra_group_id)
);

-- Effective membership. One row per (Project, person, source): the sync job
-- only touches 'entra_group' rows, owners only touch 'manual' rows.
-- A person's role in a Project is the highest role across their rows.
CREATE TABLE project_members (
    project_id  uuid        NOT NULL REFERENCES projects (project_id) ON DELETE CASCADE,
    user_id     uuid        NOT NULL REFERENCES users (user_id),
    source      text        NOT NULL CHECK (source IN ('entra_group', 'manual')),
    role        text        NOT NULL CHECK (role IN ('member', 'owner')),
    added_by    uuid        REFERENCES users (user_id),  -- NULL when added by sync
    added_at    timestamptz NOT NULL DEFAULT now(),
    synced_at   timestamptz,
    PRIMARY KEY (project_id, user_id, source)
);
CREATE INDEX project_members_user_idx ON project_members (user_id);

-- Per-Project allowlist of AI tools. A token from a client not listed here is
-- refused for this Project even if the client is approved organisation-wide.
CREATE TABLE approved_clients (
    project_id  uuid        NOT NULL REFERENCES projects (project_id) ON DELETE CASCADE,
    client_id   text        NOT NULL REFERENCES oauth_clients (client_id),
    approved_by uuid        NOT NULL REFERENCES users (user_id),
    approved_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (project_id, client_id)
);

-- Signals that map to a Project: a repository or a tracker project key.
-- Not globally unique on purpose: resolution only considers Projects the caller
-- belongs to, so one Project cannot squat another's repo.
CREATE TABLE project_sources (
    source_id   uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
    project_id  uuid        NOT NULL REFERENCES projects (project_id) ON DELETE CASCADE,
    kind        text        NOT NULL CHECK (kind IN ('repo', 'tracker_project')),
    value       text        NOT NULL,      -- normalised, e.g. 'github.com/ness/billing-service', 'PROJ'
    tracker_id  uuid        REFERENCES trackers (tracker_id),
    added_by    uuid        NOT NULL REFERENCES users (user_id),
    added_at    timestamptz NOT NULL DEFAULT now(),
    CHECK ((kind = 'tracker_project') = (tracker_id IS NOT NULL)),
    UNIQUE (project_id, kind, value)
);
CREATE INDEX project_sources_lookup_idx ON project_sources (kind, value);

-- Client names and other terms the content guard redacts for this Project.
CREATE TABLE guard_terms (
    term_id     uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
    project_id  uuid        NOT NULL REFERENCES projects (project_id) ON DELETE CASCADE,
    term        text        NOT NULL CHECK (char_length(term) BETWEEN 2 AND 200),
    added_by    uuid        NOT NULL REFERENCES users (user_id),
    added_at    timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX guard_terms_uq ON guard_terms (project_id, lower(term));

-- Retention per Project. The retention job deletes a Project's content once
-- engagement_end + keep_after_end has passed.
CREATE TABLE retention_rules (
    project_id     uuid        PRIMARY KEY REFERENCES projects (project_id) ON DELETE CASCADE,
    engagement_end date,
    keep_after_end interval    NOT NULL DEFAULT '6 months',
    draft_ttl      interval    NOT NULL DEFAULT '7 days' CHECK (draft_ttl BETWEEN '1 day' AND '30 days'),
    purge_window   interval    NOT NULL DEFAULT '7 days' CHECK (purge_window BETWEEN '1 day' AND '30 days'),
    updated_by     uuid        NOT NULL REFERENCES users (user_id),
    updated_at     timestamptz NOT NULL DEFAULT now()
);

-- -----------------------------------------------------------------------------
-- Work Items, Aliases and session binding
-- -----------------------------------------------------------------------------

CREATE TABLE work_items (
    work_item_id      uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
    project_id        uuid        NOT NULL REFERENCES projects (project_id) ON DELETE CASCADE,
    title             text        NOT NULL CHECK (char_length(title) BETWEEN 1 AND 200),
    status            text        NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'done')),
    status_source     text        NOT NULL DEFAULT 'service' CHECK (status_source IN ('service', 'tracker')),
    tracker_id        uuid        REFERENCES trackers (tracker_id),
    ticket_key        text,
    tracker_synced_at timestamptz,
    done_at           timestamptz,
    done_by           uuid        REFERENCES users (user_id),
    created_by        uuid        NOT NULL REFERENCES users (user_id),
    created_at        timestamptz NOT NULL DEFAULT now(),
    last_published_at timestamptz,                         -- for "last updated N days ago"
    CHECK ((tracker_id IS NULL) = (ticket_key IS NULL)),
    CHECK (status_source = 'service' OR ticket_key IS NOT NULL),
    CHECK ((status = 'done') = (done_at IS NOT NULL)),
    UNIQUE (work_item_id, project_id),                     -- target for composite FKs
    UNIQUE (project_id, tracker_id, ticket_key)
);
CREATE INDEX work_items_list_idx  ON work_items (project_id, status, last_published_at DESC);
CREATE INDEX work_items_title_trgm ON work_items USING gin (title gin_trgm_ops);

CREATE TABLE aliases (
    alias_id     uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
    project_id   uuid        NOT NULL,
    work_item_id uuid        NOT NULL,
    kind         text        NOT NULL CHECK (kind IN ('ticket', 'branch', 'pr', 'title', 'other')),
    value        text        NOT NULL CHECK (char_length(value) BETWEEN 1 AND 500),
    value_norm   text        GENERATED ALWAYS AS (lower(btrim(value))) STORED,
    added_by     uuid        NOT NULL REFERENCES users (user_id),
    added_at     timestamptz NOT NULL DEFAULT now(),
    FOREIGN KEY (work_item_id, project_id)
        REFERENCES work_items (work_item_id, project_id) ON DELETE CASCADE
);
CREATE UNIQUE INDEX aliases_project_value_uq ON aliases (project_id, value_norm);   -- one Work Item per Alias
CREATE INDEX aliases_work_item_idx ON aliases (work_item_id);
CREATE INDEX aliases_value_trgm ON aliases USING gin (value_norm gin_trgm_ops);

-- One row per chat bound to a Work Item. Writes carry the session id, never a
-- Project or Work Item chosen by the model.
CREATE TABLE sessions (
    session_id    uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id       uuid        NOT NULL REFERENCES users (user_id),
    client_id     text        NOT NULL REFERENCES oauth_clients (client_id),
    project_id    uuid        NOT NULL,
    work_item_id  uuid        NOT NULL,
    switched_from uuid        REFERENCES sessions (session_id) ON DELETE SET NULL,
    created_at    timestamptz NOT NULL DEFAULT now(),
    last_seen_at  timestamptz NOT NULL DEFAULT now(),
    expires_at    timestamptz NOT NULL,
    ended_at      timestamptz,
    end_reason    text        CHECK (end_reason IN ('switched', 'expired', 'ended')),
    CHECK ((ended_at IS NULL) = (end_reason IS NULL)),
    CHECK (expires_at > created_at),
    FOREIGN KEY (work_item_id, project_id)
        REFERENCES work_items (work_item_id, project_id) ON DELETE CASCADE
);
CREATE INDEX sessions_active_idx ON sessions (user_id, work_item_id) WHERE ended_at IS NULL;

-- -----------------------------------------------------------------------------
-- Per-person current state (the only rewritable content)
-- -----------------------------------------------------------------------------

-- The draft columns are what the author last wrote; the published_* columns
-- are what teammates see, copied at publish. Optimistic concurrency on version.
CREATE TABLE contributor_state (
    work_item_id         uuid        NOT NULL REFERENCES work_items (work_item_id) ON DELETE CASCADE,
    user_id              uuid        NOT NULL REFERENCES users (user_id),
    current_state        text        NOT NULL CHECK (char_length(current_state) <= 800),
    next_steps           jsonb       NOT NULL DEFAULT '[]'
                                     CHECK (jsonb_typeof(next_steps) = 'array' AND jsonb_array_length(next_steps) <= 10),
    version              integer     NOT NULL DEFAULT 1 CHECK (version > 0),
    client_id            text        NOT NULL REFERENCES oauth_clients (client_id),
    session_id           uuid        REFERENCES sessions (session_id) ON DELETE SET NULL,
    updated_at           timestamptz NOT NULL DEFAULT now(),
    published_state      text        CHECK (char_length(published_state) <= 800),
    published_next_steps jsonb       CHECK (jsonb_typeof(published_next_steps) = 'array'),
    published_version    integer     CHECK (published_version <= version),
    published_at         timestamptz,
    CHECK ((published_at IS NULL) = (published_version IS NULL)),
    PRIMARY KEY (work_item_id, user_id)
);

-- -----------------------------------------------------------------------------
-- Entries: the unit of sharing (append-only)
-- -----------------------------------------------------------------------------

CREATE TABLE entries (
    entry_id         char(26)    PRIMARY KEY CHECK (entry_id ~ '^[0-9A-HJKMNP-TV-Z]{26}$'),  -- ULID, set by the app
    project_id       uuid        NOT NULL,
    work_item_id     uuid        NOT NULL,
    type             text        NOT NULL CHECK (type IN ('decision', 'dead_end', 'done', 'question', 'answer', 'note', 'link')),
    body             jsonb       NOT NULL CHECK (jsonb_typeof(body) = 'object' AND octet_length(body::text) <= 4000),
    links            jsonb       NOT NULL DEFAULT '[]' CHECK (jsonb_typeof(links) = 'array' AND jsonb_array_length(links) <= 10),
    supersedes_id    char(26),
    answers_id       char(26),
    author_id        uuid        NOT NULL REFERENCES users (user_id),
    client_id        text        NOT NULL REFERENCES oauth_clients (client_id),
    session_id       uuid        REFERENCES sessions (session_id) ON DELETE SET NULL,
    state            text        NOT NULL DEFAULT 'draft' CHECK (state IN ('draft', 'published', 'hidden', 'deleted')),
    created_at       timestamptz NOT NULL DEFAULT now(),
    published_at     timestamptz,
    publish_trigger  text        CHECK (publish_trigger IN ('post_commit', 'pre_push', 'session_end', 'hand_off', 'auto', 'review')),
    published_commit text,
    hidden_at        timestamptz,
    hidden_by        uuid        REFERENCES users (user_id),
    hide_reason      text        CHECK (char_length(hide_reason) <= 500),
    hard_delete_at   timestamptz,
    restored_at      timestamptz,
    restored_by      uuid        REFERENCES users (user_id),
    deleted_at       timestamptz,

    UNIQUE (entry_id, work_item_id),                   -- target for same-Work-Item references
    FOREIGN KEY (work_item_id, project_id)
        REFERENCES work_items (work_item_id, project_id) ON DELETE CASCADE,
    FOREIGN KEY (supersedes_id, work_item_id) REFERENCES entries (entry_id, work_item_id),
    FOREIGN KEY (answers_id,    work_item_id) REFERENCES entries (entry_id, work_item_id),

    -- required body keys per type (deleted entries have an empty body)
    CHECK (state = 'deleted' OR CASE type
        WHEN 'decision' THEN body ?& ARRAY['what', 'why']
        WHEN 'dead_end' THEN body ?& ARRAY['what', 'why']
        WHEN 'done'     THEN body ?  'what'
        WHEN 'question' THEN body ?  'text'
        WHEN 'answer'   THEN body ?  'text'
        WHEN 'note'     THEN body ?  'text'
        WHEN 'link'     THEN jsonb_array_length(links) > 0
    END),
    CHECK ((type = 'answer') = (answers_id IS NOT NULL)),
    CHECK (supersedes_id IS NULL OR supersedes_id <> entry_id),
    -- state-dependent columns
    CHECK (state = 'draft' OR (published_at IS NOT NULL AND publish_trigger IS NOT NULL)),
    CHECK (state <> 'hidden' OR (hidden_at IS NOT NULL AND hidden_by IS NOT NULL AND hard_delete_at > hidden_at)),
    CHECK (state <> 'deleted' OR (deleted_at IS NOT NULL AND body = '{}'::jsonb AND links = '[]'::jsonb))
);
CREATE INDEX entries_read_idx    ON entries (work_item_id, state, created_at);
CREATE INDEX entries_drafts_idx  ON entries (author_id, created_at) WHERE state = 'draft';
CREATE INDEX entries_purge_idx   ON entries (hard_delete_at) WHERE state = 'hidden';
CREATE INDEX entries_answers_idx ON entries (answers_id) WHERE answers_id IS NOT NULL;
CREATE INDEX entries_supersedes_idx ON entries (supersedes_id) WHERE supersedes_id IS NOT NULL;

-- Which guard rule fired where. Never the matched text.
CREATE TABLE redactions (
    redaction_id  bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    entry_id      char(26)    REFERENCES entries (entry_id) ON DELETE CASCADE,
    state_work_item_id uuid,
    state_user_id uuid,
    detector      text        NOT NULL CHECK (detector IN ('secret', 'pii', 'client_name')),
    rule_id       text        NOT NULL,           -- e.g. 'aws-access-key', 'pii.email'
    field_path    text        NOT NULL,           -- e.g. 'body.why', 'current_state'
    detected_at   timestamptz NOT NULL DEFAULT now(),
    FOREIGN KEY (state_work_item_id, state_user_id)
        REFERENCES contributor_state (work_item_id, user_id) ON DELETE CASCADE,
    CHECK ((entry_id IS NOT NULL) <> (state_work_item_id IS NOT NULL)),
    CHECK ((state_work_item_id IS NULL) = (state_user_id IS NULL))
);
CREATE INDEX redactions_entry_idx ON redactions (entry_id);

-- -----------------------------------------------------------------------------
-- Audit (insert-only, no foreign keys so it outlives what it describes)
-- -----------------------------------------------------------------------------

CREATE TABLE audit_events (
    event_id      bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    occurred_at   timestamptz NOT NULL DEFAULT now(),
    actor_kind    text        NOT NULL CHECK (actor_kind IN ('user', 'job', 'service_admin')),
    actor_user_id uuid,
    actor_client_id text,
    action        text        NOT NULL CHECK (action ~ '^[a-z_]+\.[a-z_]+$'),   -- e.g. 'entry.purge'
    project_id    uuid,
    work_item_id  uuid,
    entry_id      char(26),
    reason        text        CHECK (char_length(reason) <= 500),
    detail        jsonb       NOT NULL DEFAULT '{}' CHECK (jsonb_typeof(detail) = 'object'),  -- ids and counts, never content
    CHECK (actor_kind = 'job' OR actor_user_id IS NOT NULL)
);
CREATE INDEX audit_project_idx ON audit_events (project_id, occurred_at);
CREATE INDEX audit_actor_idx   ON audit_events (actor_user_id, occurred_at);

-- -----------------------------------------------------------------------------
-- Triggers that enforce invariants
-- -----------------------------------------------------------------------------

-- Entries: content never changes; state only moves forward along
--   draft -> published -> hidden -> deleted, with hidden -> published (restore).
-- Only drafts may be deleted, except by jobs, the owner and FK cascades.
CREATE FUNCTION entries_guard() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    privileged boolean := pg_has_role(current_user, 'handoff_jobs', 'MEMBER')
                       OR pg_has_role(current_user, 'handoff_owner', 'MEMBER');
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF OLD.state <> 'draft' AND NOT privileged THEN
            RAISE EXCEPTION 'entry % is %, only drafts can be deleted', OLD.entry_id, OLD.state
                USING ERRCODE = 'check_violation';
        END IF;
        RETURN OLD;
    END IF;

    IF (NEW.entry_id, NEW.project_id, NEW.work_item_id, NEW.type, NEW.supersedes_id, NEW.answers_id,
        NEW.author_id, NEW.client_id, NEW.created_at)
       IS DISTINCT FROM
       (OLD.entry_id, OLD.project_id, OLD.work_item_id, OLD.type, OLD.supersedes_id, OLD.answers_id,
        OLD.author_id, OLD.client_id, OLD.created_at) THEN
        RAISE EXCEPTION 'entry % identity and provenance are immutable', OLD.entry_id
            USING ERRCODE = 'check_violation';
    END IF;

    IF NOT ((OLD.state = NEW.state)
         OR (OLD.state = 'draft'     AND NEW.state = 'published')
         OR (OLD.state = 'published' AND NEW.state = 'hidden')
         OR (OLD.state = 'hidden'    AND NEW.state IN ('published', 'deleted'))) THEN
        RAISE EXCEPTION 'entry % cannot move from % to %', OLD.entry_id, OLD.state, NEW.state
            USING ERRCODE = 'check_violation';
    END IF;

    IF (NEW.body, NEW.links) IS DISTINCT FROM (OLD.body, OLD.links)
       AND NOT (NEW.state = 'deleted' AND OLD.state = 'hidden') THEN
        RAISE EXCEPTION 'entry % content is immutable; supersede it instead', OLD.entry_id
            USING ERRCODE = 'check_violation';
    END IF;

    RETURN NEW;
END $$;

CREATE TRIGGER entries_guard
    BEFORE UPDATE OR DELETE ON entries
    FOR EACH ROW EXECUTE FUNCTION entries_guard();

-- Projects keep at least one owner. Deferred so an owner can be swapped in one
-- transaction. Skipped when the Project itself is gone (retention delete).
CREATE FUNCTION project_keeps_owner() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    pid uuid := CASE WHEN TG_OP = 'INSERT' THEN NEW.project_id ELSE OLD.project_id END;
BEGIN
    IF EXISTS (SELECT 1 FROM projects WHERE project_id = pid)
       AND NOT EXISTS (SELECT 1 FROM project_members
                       WHERE project_id = pid AND role = 'owner') THEN
        RAISE EXCEPTION 'project % must keep at least one owner', pid
            USING ERRCODE = 'check_violation';
    END IF;
    RETURN NULL;
END $$;

-- a new Project must get its creator as owner in the same transaction
CREATE CONSTRAINT TRIGGER project_created_with_owner
    AFTER INSERT ON projects
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION project_keeps_owner();

CREATE CONSTRAINT TRIGGER project_keeps_owner
    AFTER UPDATE OR DELETE ON project_members
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION project_keeps_owner();

-- Audit is insert-only for everyone except the owner (retention of the audit
-- log itself is decided with the DPO; see docs/database.md).
CREATE FUNCTION audit_insert_only() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT pg_has_role(current_user, 'handoff_owner', 'MEMBER') THEN
        RAISE EXCEPTION 'audit_events is insert-only' USING ERRCODE = 'insufficient_privilege';
    END IF;
    RETURN COALESCE(NEW, OLD);
END $$;

CREATE TRIGGER audit_insert_only
    BEFORE UPDATE OR DELETE ON audit_events
    FOR EACH ROW EXECUTE FUNCTION audit_insert_only();

-- -----------------------------------------------------------------------------
-- Privileges
-- -----------------------------------------------------------------------------

GRANT USAGE ON SCHEMA handoff TO handoff_app, handoff_jobs;
GRANT SELECT ON ALL TABLES IN SCHEMA handoff TO handoff_app, handoff_jobs;
GRANT USAGE ON ALL SEQUENCES IN SCHEMA handoff TO handoff_app, handoff_jobs;

-- MCP server
GRANT INSERT, UPDATE         ON users, sessions, work_items, contributor_state, projects, retention_rules TO handoff_app;
GRANT INSERT, UPDATE, DELETE ON project_members, project_groups, approved_clients,
                                project_sources, guard_terms TO handoff_app;
GRANT INSERT, DELETE         ON aliases TO handoff_app;
GRANT INSERT                 ON redactions, audit_events TO handoff_app;
GRANT INSERT, DELETE         ON entries TO handoff_app;                       -- DELETE limited to drafts by trigger
GRANT UPDATE (state, published_at, publish_trigger, published_commit,
              hidden_at, hidden_by, hide_reason, hard_delete_at,
              restored_at, restored_by)
                             ON entries TO handoff_app;                       -- never body or links

-- Scheduled jobs: everything the app can do (handoff_jobs is a member of
-- handoff_app, see roles.sql), plus content deletion, sync and retention
GRANT UPDATE (body, links, deleted_at) ON entries TO handoff_jobs;
GRANT DELETE ON projects, sessions TO handoff_jobs;   -- users are disabled or pseudonymised, never deleted
GRANT INSERT, UPDATE ON oauth_clients, trackers TO handoff_jobs;
