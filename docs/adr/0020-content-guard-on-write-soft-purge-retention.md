# ADR-0020: Content guard on every write, soft Purge with a restore window, retention per Project

- **Status:** Proposed. To be accepted or rejected after the pilot and DPO review.
- **Date:** 2026-12-14
- **Would amend:** [ADR-0007](0007-secrets-instruction-redaction-purge.md), [ADR-0014](0014-anyone-creates-projects-owners-manage-members.md) (Purge), and "kept permanently" in [ADR-0005](0005-versioned-updates-reject-stale-ai-merges.md)
- **Prompted by:** [architecture critique](../reviews/2026-12-11-architecture-critique.md) P4, P8, P10

## Context

ADR-0007 redacts secret patterns only, and lets any member Purge permanently and at once. The critique found three problems:
- The real exposure is client names and personal data (P4).
- One compromised account could erase history with no undo (P8).
- Keeping every Version forever clashes with GDPR and with client contracts that require deletion (P10).

## Decision

- The **content guard** runs on every Entry and every state change **before it is stored**, including drafts. It uses three detectors:
  1. secret rules (gitleaks-style, versioned data the service admin can update)
  2. a PII detector (for example Presidio)
  3. the Project's **guard terms** (client names and similar)
- Matches become `[REDACTED]`. A redaction record keeps detector, rule and field, **never the matched text**. The write still succeeds.
- If the PII detector is unavailable, writes are **refused** rather than stored unscanned.
- **Purge is soft first.** Any member can Purge a published Entry with a reason, which hides it from everyone at once and alerts owners and Sentinel. An owner or service admin can **restore** it within the Purge window (default 7 days). After that, a job empties the content permanently and keeps a tombstone.
- **Retention per Project:** engagement end plus a set period (default 6 months). After it passes, everything but the audit log is deleted.
- **Backups are kept no longer than the Purge window,** so purged text ages out.
- The audit log is insert-only and never holds content. How long it is kept is set with the DPO.

## Consequences

- **No unredacted secret is ever stored,** not in drafts and not in backups.
- **Client names are caught when the Project lists them.** Paraphrased leaks still rely on drafts, review and Purge.
- **A compromised account can't erase history instantly.** Owners have 7 days to restore, and every Purge raises an alert.
- **Purged content stays readable to owners and admins for up to 7 days.** That's the price of being able to undo a Purge.
- **Deletion when an engagement ends is automatic,** once someone records the engagement end date.
- **The guard adds latency to every write.** Target: under 100 ms at p95.
- **Per-person activity records still exist** (the audit log), so the DPIA is needed before the pilot ([SRS NFR-C1](../SRS.md#54-privacy-and-compliance)).
