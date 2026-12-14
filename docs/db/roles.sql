-- =============================================================================
-- Handoff Service: database roles. Run once per server, as an administrator,
-- before schema.sql.
--
-- On Azure Database for PostgreSQL the three roles are Entra principals:
-- create them with pgaadauth_create_principal() for the managed identities of
-- the migration pipeline, the MCP server Container App and the Container Apps
-- Jobs, instead of the plain CREATE ROLE below. No passwords are used.
-- =============================================================================

CREATE ROLE handoff_owner NOLOGIN;   -- owns the schema; migrations run as this role
CREATE ROLE handoff_app   NOLOGIN;   -- the MCP server
CREATE ROLE handoff_jobs  NOLOGIN;   -- scheduled jobs

-- jobs can do everything the app can, plus the extra grants in schema.sql
GRANT handoff_app TO handoff_jobs;

-- the database is assumed to be called "handoff"
GRANT CREATE ON DATABASE handoff TO handoff_owner;

-- pg_trgm is a trusted extension, but create it here so schema.sql does not
-- depend on extension privileges
CREATE EXTENSION IF NOT EXISTS pg_trgm;

-- Example mapping for local development only:
--   CREATE ROLE handoff_migrator LOGIN PASSWORD '...' IN ROLE handoff_owner;
--   CREATE ROLE handoff_server   LOGIN PASSWORD '...' IN ROLE handoff_app;
--   CREATE ROLE handoff_worker   LOGIN PASSWORD '...' IN ROLE handoff_jobs;
