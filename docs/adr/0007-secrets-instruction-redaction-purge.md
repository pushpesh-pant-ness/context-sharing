# ADR-0007: Secrets are handled by an instruction, Redaction in the service, and Purge

- **Status:** Accepted
- **Date:** 2026-12-11
- **Proposed change:** [ADR-0020](0020-content-guard-on-write-soft-purge-retention.md) would widen Redaction into a content guard (secrets, personal data, client names) run before storage, and make Purge restorable for 7 days.
- **Resolves:** the open safeguard question in [ADR-0002](0002-live-handoff-updated-every-turn.md) and the purge question in [ADR-0005](0005-versioned-updates-reject-stale-ai-merges.md)

## Context

Updates are live and unreviewed ([ADR-0002](0002-live-handoff-updated-every-turn.md)), and every Version is kept forever ([ADR-0005](0005-versioned-updates-reject-stale-ai-merges.md)). A secret copied into a Handoff is seen by every Project member within seconds and stays in the history. The options were:
- nothing
- an instruction only
- the service rejects updates that contain secrets
- the service redacts secrets
- Purge

## Decision

Three layers:

1. **Instruction:** the Standing instruction says *"Never include secrets, credentials or personal data in the Handoff."*
2. **Redaction in the service:** every update is scanned for secret patterns (gitleaks-style rules: API keys, tokens, passwords, connection strings, private keys). Each match is replaced with `[REDACTED]` **before** the Version is stored or anyone sees it. The rest of the update is saved.
3. **Purge:** any Project member can permanently remove a Version's content. Each Purge is recorded (who, when, which Version) without the removed content.

## Consequences

- **Secrets are stopped before storage,** so the main risk of live, unreviewed updates is contained for anything that matches a pattern.
- **Redacting instead of rejecting keeps Handoffs current:** an update with a secret is never dropped or delayed.
- **Leaks the scanner can't recognise still get through:** client names, personal details, remarks. These rely on the instruction and are cleaned up afterwards with Purge, by which point members may already have seen them.
- **False positives:** something that looks like a secret (a hash, an example key) gets redacted. That's acceptable, because the Artifact link still leads to the real content.
- **Any member can Purge,** which follows from read = write in [ADR-0006](0006-explicit-project-membership.md). A member could Purge useful history. The record shows who did it, but the content is gone for good.
- **The redaction rules must be maintained** as new secret formats appear.
