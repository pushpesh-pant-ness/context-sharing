-- Invariant tests for schema.sql. Each block says what to expect.
-- Run against an empty database after roles.sql and schema.sql:
--   psql -d handoff -f roles.sql
--   psql -d handoff -c "SET ROLE handoff_owner" -f schema.sql
--   psql -d handoff -f invariant-tests.sql
-- Last run: 2026-12-14 on postgres:16, all 23 blocks behaved as expected.
\set ON_ERROR_STOP 0
\set VERBOSITY terse
SET search_path = handoff, public;

-- seed as owner
SET ROLE handoff_owner;
INSERT INTO users (user_id, tenant_id, display_name) VALUES
 ('00000000-0000-0000-0000-00000000000a','00000000-0000-0000-0000-0000000000ff','Asha'),
 ('00000000-0000-0000-0000-00000000000b','00000000-0000-0000-0000-0000000000ff','Ben');
INSERT INTO oauth_clients (client_id, display_name, redirect_uris) VALUES
 ('claude-code','Claude Code', ARRAY['http://localhost/cb']),('cursor','Cursor',ARRAY['cursor://cb']);
RESET ROLE;

\echo '--- T1 app creates project + owner in one tx (expect OK)'
SET ROLE handoff_app;
BEGIN;
INSERT INTO projects (project_id, slug, name, created_by) VALUES ('10000000-0000-0000-0000-000000000001','billing-service','Billing service','00000000-0000-0000-0000-00000000000a');
INSERT INTO project_members (project_id,user_id,source,role,added_by) VALUES ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-00000000000a','manual','owner','00000000-0000-0000-0000-00000000000a');
INSERT INTO project_members (project_id,user_id,source,role,added_by) VALUES ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-00000000000b','manual','member','00000000-0000-0000-0000-00000000000a');
COMMIT;

\echo '--- T2 project without owner (expect ERROR at commit)'
BEGIN;
INSERT INTO projects (slug, name, created_by) VALUES ('orphan','Orphan','00000000-0000-0000-0000-00000000000a');
COMMIT;

\echo '--- T3 remove last owner (expect ERROR)'
DELETE FROM project_members WHERE user_id='00000000-0000-0000-0000-00000000000a';

\echo '--- T4 swap owner in one tx (expect OK)'
BEGIN;
UPDATE project_members SET role='owner' WHERE user_id='00000000-0000-0000-0000-00000000000b';
UPDATE project_members SET role='member' WHERE user_id='00000000-0000-0000-0000-00000000000a';
COMMIT;

\echo '--- T5 work item + aliases; duplicate alias differing in case (expect 1 ERROR)'
INSERT INTO work_items (work_item_id, project_id, title, created_by) VALUES ('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','Invoice export','00000000-0000-0000-0000-00000000000a');
INSERT INTO work_items (work_item_id, project_id, title, created_by) VALUES ('20000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001','Other thing','00000000-0000-0000-0000-00000000000a');
INSERT INTO aliases (project_id, work_item_id, kind, value, added_by) VALUES ('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','ticket','PROJ-123','00000000-0000-0000-0000-00000000000a');
INSERT INTO aliases (project_id, work_item_id, kind, value, added_by) VALUES ('10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000002','ticket',' proj-123 ','00000000-0000-0000-0000-00000000000a');

\echo '--- T6 session + draft entry (expect OK)'
INSERT INTO sessions (session_id,user_id,client_id,project_id,work_item_id,expires_at) VALUES ('30000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-00000000000a','claude-code','10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001', now()+interval '8 hours');
INSERT INTO entries (entry_id, project_id, work_item_id, type, body, author_id, client_id, session_id) VALUES
 ('01JFK3Q8Z6X2M4T0N7C5R9B1HD','10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','dead_end','{"what":"ORM streaming","why":"times out >50k rows"}','00000000-0000-0000-0000-00000000000a','claude-code','30000000-0000-0000-0000-000000000001'),
 ('01JFK3Q8Z6X2M4T0N7C5R9B1HE','10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','question','{"text":"date format?"}','00000000-0000-0000-0000-00000000000a','claude-code','30000000-0000-0000-0000-000000000001'),
 ('01JFK3Q8Z6X2M4T0N7C5R9B1HF','10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','note','{"text":"scratch"}','00000000-0000-0000-0000-00000000000a','claude-code','30000000-0000-0000-0000-000000000001');

\echo '--- T7 decision missing why (expect ERROR)'
INSERT INTO entries (entry_id, project_id, work_item_id, type, body, author_id, client_id) VALUES ('01JFK3Q8Z6X2M4T0N7C5R9B1HG','10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','decision','{"what":"CSV"}','00000000-0000-0000-0000-00000000000a','claude-code');

\echo '--- T8 entry claiming wrong project for its work item (expect ERROR)'
INSERT INTO entries (entry_id, project_id, work_item_id, type, body, author_id, client_id) VALUES ('01JFK3Q8Z6X2M4T0N7C5R9B1HH','10000000-0000-0000-0000-0000000000ee','20000000-0000-0000-0000-000000000001','note','{"text":"x"}','00000000-0000-0000-0000-00000000000a','claude-code');

\echo '--- T9 app edits body (expect ERROR permission denied)'
UPDATE entries SET body='{"text":"changed"}' WHERE entry_id='01JFK3Q8Z6X2M4T0N7C5R9B1HF';

\echo '--- T10 app discards a draft (expect DELETE 1)'
DELETE FROM entries WHERE entry_id='01JFK3Q8Z6X2M4T0N7C5R9B1HF';

\echo '--- T11 publish (expect UPDATE 2)'
UPDATE entries SET state='published', published_at=now(), publish_trigger='post_commit', published_commit='a1b2c3d' WHERE state='draft';

\echo '--- T12 app deletes a published entry (expect ERROR)'
DELETE FROM entries WHERE entry_id='01JFK3Q8Z6X2M4T0N7C5R9B1HD';

\echo '--- T13 published -> draft (expect ERROR)'
UPDATE entries SET state='draft' WHERE entry_id='01JFK3Q8Z6X2M4T0N7C5R9B1HD';

\echo '--- T14 answer on same work item (expect OK); answer pointing to another work item (expect ERROR)'
INSERT INTO entries (entry_id, project_id, work_item_id, type, body, answers_id, author_id, client_id) VALUES ('01JFM8A2000000000000000001','10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','answer','{"text":"ISO dates"}','01JFK3Q8Z6X2M4T0N7C5R9B1HE','00000000-0000-0000-0000-00000000000b','cursor');
INSERT INTO entries (entry_id, project_id, work_item_id, type, body, answers_id, author_id, client_id) VALUES ('01JFM8A2000000000000000002','10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000002','answer','{"text":"x"}','01JFK3Q8Z6X2M4T0N7C5R9B1HE','00000000-0000-0000-0000-00000000000b','cursor');

\echo '--- T15 purge: hide (expect UPDATE 1)'
UPDATE entries SET state='hidden', hidden_at=now(), hidden_by='00000000-0000-0000-0000-00000000000b', hide_reason='client name', hard_delete_at=now()+interval '7 days' WHERE entry_id='01JFK3Q8Z6X2M4T0N7C5R9B1HD';

\echo '--- T16 app tries hard delete content (expect ERROR permission denied)'
UPDATE entries SET state='deleted', deleted_at=now(), body='{}', links='[]' WHERE entry_id='01JFK3Q8Z6X2M4T0N7C5R9B1HD';

\echo '--- T17 audit insert OK, update ERROR'
INSERT INTO audit_events (actor_kind, actor_user_id, action, project_id, entry_id, reason) VALUES ('user','00000000-0000-0000-0000-00000000000b','entry.purge','10000000-0000-0000-0000-000000000001','01JFK3Q8Z6X2M4T0N7C5R9B1HD','client name');
UPDATE audit_events SET reason='x';
RESET ROLE;

\echo '--- T18 jobs hard-delete hidden entry (expect UPDATE 1)'
SET ROLE handoff_jobs;
UPDATE entries SET state='deleted', deleted_at=now(), body='{}', links='[]' WHERE entry_id='01JFK3Q8Z6X2M4T0N7C5R9B1HD';

\echo '--- T19 deleted -> published (expect ERROR)'
UPDATE entries SET state='published' WHERE entry_id='01JFK3Q8Z6X2M4T0N7C5R9B1HD';

\echo '--- T20 contributor state optimistic concurrency (expect UPDATE 1 then UPDATE 0)'
INSERT INTO contributor_state (work_item_id,user_id,current_state,client_id) VALUES ('20000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-00000000000a','Batch works to 200k','claude-code');
UPDATE contributor_state SET current_state='v2', version=version+1 WHERE work_item_id='20000000-0000-0000-0000-000000000001' AND user_id='00000000-0000-0000-0000-00000000000a' AND version=1;
UPDATE contributor_state SET current_state='stale', version=version+1 WHERE work_item_id='20000000-0000-0000-0000-000000000001' AND user_id='00000000-0000-0000-0000-00000000000a' AND version=1;

\echo '--- T21 redaction row on entry (expect OK)'
INSERT INTO redactions (entry_id, detector, rule_id, field_path) VALUES ('01JFK3Q8Z6X2M4T0N7C5R9B1HE','secret','aws-access-key','body.text');

\echo '--- T22 fuzzy title lookup (expect Invoice export)'
SELECT title, round(similarity(title,'invoice exports')::numeric,2) AS sim FROM work_items WHERE title % 'invoice exports';

\echo '--- T23 retention: jobs delete whole project, cascades through published entries (expect DELETE 1)'
DELETE FROM projects WHERE slug='billing-service';
SELECT (SELECT count(*) FROM entries) AS entries_left, (SELECT count(*) FROM audit_events) AS audit_kept;
RESET ROLE;
