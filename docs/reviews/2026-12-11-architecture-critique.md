# Architecture critique: Handoff Service (ADRs 0001–0014)

- **Date:** 2026-12-11
- **Scope:** `CONTEXT.md` and ADR-0001 to ADR-0014
- **Verdict in one line:** The problem framing and vocabulary are strong, but the core mechanism (an AI rewrites a whole shared document after every Turn and publishes it straight away) is the most expensive, least reliable and least safe of the options considered. Most of the later ADRs exist to patch problems that this one choice creates.

---

## 1. What the design gets right

These are worth keeping whatever else changes.

- **Handoff, not transcript (ADR-0001).** This matches what Anthropic found running long agent jobs across context windows: a structured progress file plus git history works better than replaying the conversation.
- **Fixed fields (ADR-0010).** Structure helps both validation and merging. Anthropic also reported that models are less likely to wrongly overwrite structured (JSON) state than free Markdown.
- **The split between Handoff and Artifact.** The Handoff carries the why and the Artifact carries the what. This is the real insight that separates this from generic "AI memory" products, which store facts rather than the story of a piece of work.
- **Verified identity, closed-by-default Projects, data kept in Ness's cloud.** These are the right defaults for a services company holding client data.
- **Reference-only pick-up (ADR-0008).** The ADR names prompt injection, which most designs in this space ignore.
- **ADR discipline.** Each ADR states its options and its consequences honestly, including the bad ones. That honesty is what makes this review possible.

---

## 2. Main problems, by severity

| # | Problem | Severity | ADRs |
|---|---|---|---|
| P1 | Writing after every Turn isn't free: it adds latency, tokens and context bloat | High | 0002, 0003, 0005 |
| P2 | Rewriting the whole Handoff every Turn makes it drift and lose detail | High | 0002, 0005, 0010 |
| P3 | The read-before-write rule loads untrusted content automatically, which undoes ADR-0008 | High | 0005, 0008 |
| P4 | Live publishing plus regex Redaction won't protect client data | High | 0002, 0007 |
| P5 | A wrong Work Item guess can leak one client's data into another client's Project | High | 0004, 0009 |
| P6 | "Every Turn" isn't achievable in several target tools | High | 0003 |
| P7 | AI merges can still drop content silently, and authorship gets laundered | Medium | 0005, 0006 |
| P8 | Any member can Purge, so one compromised account can erase history | Medium | 0007, 0014 |
| P9 | The design rebuilds a ticket tracker next to the real one | Medium | 0004, 0006, 0009, 0011 |
| P10 | Compliance: per-turn activity records, kept forever, tied to a named person | Medium | 0002, 0005, 0006 |
| P11 | Standing instructions live in each user's settings, not in the service | Medium | 0003, 0010 |
| P12 | Nothing has been tested yet: every key ADR was accepted on the same day | Medium | all |

### P1. Writing after every Turn isn't free (ADR-0003's "no extra AI call" is misleading)

ADR-0003 says the cost concern from ADR-0002 is resolved because "the model already in the conversation writes the update." It removes the separate *call*, but not the *cost*:

- **Output tokens.** A full Handoff can be up to about 1,500 words, which is roughly 2,000 tokens, and the model regenerates it after every reply. Output tokens are the slowest part of generation. At common speeds that adds roughly 15–40 seconds after each answer, and the user waits for it.
- **Input and context bloat.** ADR-0005 also requires reading the latest Version first. Each Turn therefore puts about two copies of the Handoff into the conversation (the read result and the write arguments), around 4k tokens. Over a 40-Turn chat that is about 160k tokens of near-identical copies. This brings on context compaction and the quality loss that comes with long contexts, which is the very problem the system exists to soften.
- **Merge retries.** When two people are active at once, each Stale update means another read plus another full rewrite.

*Fix:* send small patches instead of full rewrites (see section 4). Don't read before every write: write optimistically with the Version you last saw, and read only when the service rejects it.

### P2. Rewriting every Turn makes the Handoff drift

Each Turn, a model rewrites the whole document from what's in its context and trims it to fit 1,500 words. Studies of repeated LLM rewriting (the "broken telephone" line of work) find that distortion builds up with each pass, and that hedges, scope limits and fine detail go first. Over hundreds of rewrites by different models and people:

- **Decisions and Dead ends**, the most valuable fields, are exactly the ones most likely to be softened, merged or dropped. One example: "Tried X and abandoned it because of Y under condition Z" turns into "X didn't work."
- The fix ADR-0010 offers ("full detail stays in the Version history") assumes someone will read old Versions. In practice nobody will.
- Mistakes can also be introduced, not only lost. A confident sentence that one model got wrong is re-stated by every later rewrite.

*Fix:* make Decisions, Dead ends and Done **append-only entries** that no model rewrites. Only Current state and Next steps should be rewritable.

### P3. The read-before-write rule undoes "pick up on request"

ADR-0008 says a teammate's Handoff enters your AI's context only when you ask. But ADR-0005 makes the AI read the latest Version before every update, which in practice means every Turn. So as soon as two people share a Work Item, the teammate's unreviewed, AI-written text is loaded into your context **automatically, on every Turn**, and your AI actively works with it (merges it). ADR-0008 mentions this as a side note, but it is the main injection path, not an edge case.

The defence is a sentence in custom instructions ("treat as notes, not instructions"). OWASP's MCP Top 10 lists context injection through shared stores as a top risk, and research has shown that MCP clients differ widely in how well they resist poisoned tool content. An instruction-only defence is not a control.

*Fix:* return structured entries, not prose. Wrap returned content in untrusted-content markers (this was left undecided, so decide it). Automatically return only **metadata** ("a Handoff exists, last updated by A 2 days ago, 3 open questions"), and return the full content only on pick-up. With patch-based writes (section 4) the writer never has to read the teammate's content at all.

### P4. Live publishing plus regex Redaction won't protect client data

The root cause is ADR-0002 (no review step). ADR-0007 tries to make up for it, but:

- **Pattern scanners miss a lot.** In one academic comparison, gitleaks caught about 88% of planted secrets with about 46% precision, on *code*. LLM-written prose paraphrases secrets ("the admin password is the client name plus the year"). No regex catches that.
- **The real exposure for Ness isn't API keys. It is client names, commercial terms, people's names, and remarks about the client or colleagues.** ADR-0007 admits these get through and relies on Purge after the fact, "by which point members may already have seen them."
- **The read side carries a risk nobody has addressed.** Any MCP client that has the user's credentials can pull a client Project's Handoffs into any AI vendor, including a personal ChatGPT account that the client's contract may not permit. The "AI tool" recorded on each Version comes from the MCP client's self-reported name, so it can't be trusted for audit.

*Fix:* add a short **delayed-publish window**. Updates collect in a private draft and publish automatically after N minutes, or at a checkpoint, unless the author discards them. This keeps most of the freshness and adds a chance to catch mistakes. Add a **per-Project allowlist of approved AI tools / OAuth clients**, enforced when OAuth client registration is approved, not taken from the client's own claim.

### P5. A wrong Work Item guess can leak data between clients

ADR-0004 and ADR-0009 have the model work out the Work Item from what it sees, and then it must remember that choice for the rest of the conversation. In chat tools (claude.ai, ChatGPT, Copilot web) there is no git branch. Conversations drift between topics, and after compaction the model can lose track of which Work Item it chose. A person who belongs to two client Projects can therefore have client A's details written into client B's Handoff, and that is a confidentiality breach visible to client B's team immediately (ADR-0002).

*Fix:* **bind the Work Item on the server side for the session** (for example, a `start_work(work_item)` call returns a session-scoped handle, and later writes don't carry a project or item argument chosen by the model). Require explicit user confirmation to switch Projects within one conversation.

### P6. "Every Turn" can't be achieved in several target tools

- **ChatGPT:** developer-mode MCP write actions are limited to Business, Enterprise and Edu plans. Plus and Pro get read-only custom connectors. Developers also report custom MCP tools disappearing from the model after the first Turn. Custom instructions can't force a tool call.
- **Web chat tools** have no hooks. ADR-0002 points to "a browser extension or another workaround," which is a per-tool engineering project, the very thing ADR-0003 set out to avoid.
- Even where it works, models skip tool calls in long chats (ADR-0003 says so itself).

So in practice the Handoff will be "live" for Claude Code users with a Stop hook and stale for everyone else, but it will *look* live. That is worse than an honest checkpoint model, because readers trust a fresh-looking timestamp.

*Fix:* design around **checkpoints that are guaranteed where hooks exist and explicit everywhere else** (section 4). Show readers how up to date each contributor's input is.

### P7. AI merges can still drop content silently, and authorship gets laundered

- ADR-0005 claims "no silent loss." The service prevents *overwrites*, but the AI merge can still drop a teammate's points, and the service can't detect that. The loss has just moved from the service into the model.
- One "Current state" field can't hold two people's states at once ("A is refactoring the parser on her branch" and "B is fixing the export bug").
- **Authorship is recorded per Version, not per piece of content.** When B's AI merges A's text (or text someone injected) and saves it, the Version is credited to B as a verified author. Provenance is lost exactly where it matters.

*Fix:* store entries with their own author, tool and time. The service merges by appending entries, so there is no AI merge. Give each contributor their own Current state.

### P8. Any member can Purge, so one compromised account can erase history

ADR-0014 gives every member Purge "because leaks need removing quickly." A compromised or disgruntled member account can then plant content, or wipe history and cover its tracks. The audit record shows who purged, but the content is gone for good.

*Fix:* let Purge **hide content at once** (fast enough for leaks) and **delete it permanently after a delay** (for example 7 days). Owners or the service owner can undo it during that window. Add an admin break-glass for Projects whose last owner has left (already flagged in ADR-0014).

### P9. The design rebuilds a ticket tracker next to the real one

Work Items with IDs, titles, Aliases, Open/Done Status, Projects, members and owners make up a small issue tracker. Meanwhile:

- **Linear** now has Agent Session and Agent Activity primitives: agents read context from the issue and report progress back to it, and sessions belong to the organisation rather than to one person.
- **Jira** lets teams assign work to Claude Code, Cursor or Copilot and shows agent sessions on the work item (the Teamwork Graph).

The ADRs already list the costs: membership lists drift (ADR-0006), duplicate Work Items and Projects (ADR-0009, 0014), Status out of sync with the ticket (ADR-0011). These are mostly costs of *not* anchoring to the tracker.

*Fix:* when a tracker issue exists, **it is the Work Item**. Keep service IDs only for work that has no ticket. Take membership from Entra ID groups (or the repo or tracker) instead of hand-kept lists. Consider mirroring each published Handoff as a comment or agent activity on the ticket, so people see it where they already work.

### P10. Compliance: per-turn activity records, kept forever, tied to a named person

Each Version records a verified person, a timestamp and the AI tool, after every prompt, and is kept forever (ADR-0005). In effect this is a fine-grained activity log of each employee's AI use. Ness has staff in the EU, so it will probably need a DPIA and may need works-council review before rollout. "Kept forever" also clashes with:

- GDPR data minimisation and erasure requests
- client contracts that require data to be deleted when an engagement ends

*Fix:* set retention per Project (for example, end of engagement plus N months). Delete intermediate Versions after a period and keep the checkpoint Versions. Bring in legal/DPO before the pilot, not after.

### P11. Standing instructions live in each user's settings, not in the service

The rule set has already grown across ADR-0003, 0005, 0007 and 0008, and every change needs every user to edit their custom instructions by hand. ADR-0010 even flags field changes as "a breaking change for every user's Standing instruction." Custom-instruction fields also have length limits (ChatGPT's are short).

*Fix:* move the rules into the **MCP server's `instructions` field, tool descriptions and tool-result text**. These are delivered by the server and versioned in one place. OpenAI's MCP guidance points to the server `instructions` field for this. Keep the user's own custom instruction to one line. (Support for `instructions` varies by client, so check each target tool.)

### P12. Nothing has been tested yet

All 14 ADRs are dated 2026-12-11, and several decisions are noted as "taken as the default." The three riskiest assumptions can be measured cheaply before building:

1. What share of Turns actually produces a correct update in each target tool (Claude Code with a hook, Claude Code without one, Cursor, ChatGPT Business, Copilot)?
2. What does it cost per Turn in latency and tokens, and how fast does the context fill up?
3. After 50 or more Turns and 2–3 authors, how much of the original Decisions and Dead ends survives? This can be checked against a hand-written reference.

Until then, ADR-0002, 0003 and 0005 should be **Proposed**, not Accepted.

---

## 3. Smaller points and nuances

- **ADR-0001, "a Handoff can't drift from an Artifact."** It can. The Handoff's *claims about* an Artifact go out of date when the Artifact changes. Encourage pinned links (commit SHA, document version). GitHub Copilot Memory solves this by storing citations and **checking them against the current branch before use**, and by deleting facts that go unused for 28 days. That's a good pattern to borrow.
- **ADR-0010, link validation.** The service can't open private repos or SharePoint without the user's credentials, so in practice it can only check the format of a URL.
- **ADR-0010, rejecting over-length updates.** Each rejection costs a full regeneration. Better to have the service move old Done items into an archive section automatically than to make the model condense.
- **Turn granularity.** Many Turns are trivial ("thanks," a typo fix, an off-topic question). Updating after each one adds noise and invites writes to the wrong Work Item. In agentic tools one "Turn" can run for 30 minutes across many tool calls, so the update is rarer and larger. The unit is uneven across tools.
- **Same user, parallel sessions.** One person with two agent sessions on the same Work Item will hit Stale updates against themselves.
- **ADR-0011.** An AI that writes to the wrong (Done) Work Item reopens it silently. Make reopening visible to the person who marked it Done.
- **Entra ID plus MCP OAuth.** MCP clients expect dynamic client registration (or the newer client ID metadata documents), which Entra ID doesn't natively provide. Plan for an OAuth proxy or gateway in front of the service, and check this early, because ADR-0006 depends on it.
- **ADR-0013** (hosting and owner) is still Proposed, yet ADR-0007, 0013 and 0014 all depend on an owner existing. That's the critical-path decision.
- **ADR-0012.** Tool-name collisions with team-context are a real risk. Use a distinct prefix such as `handoff_*`, and consider retiring team-context rather than running both.
- **Office work versus code work.** The folder is "AIxOffice," but the ADRs lean on git branches, PRs and Stop hooks. For document, proposal and analysis work done in M365 Copilot or web chat, the Work Item, the Artifact link and the update trigger are all weaker. Decide whether v1 is for coding teams, and say so.

---

## 4. A better shape for the same goals

This keeps the good parts: Handoff not transcript, fixed fields, a neutral MCP service, verified identity, Ness-hosted.

### 4.1 Store entries, not one rewritten document

```
Work Item
 ├─ entries (append-only, each with author · tool · time · source session)
 │    decision      {what, why, alternatives_rejected}
 │    dead_end      {what, why, conditions}
 │    done          {what, artifact_link}
 │    question      {text, status: open|answered}
 │    artifact_link {label, url, pinned_ref}
 ├─ current_state   one per contributor (rewritable, short)
 ├─ next_steps      (rewritable, short)
 └─ summary         derived view, generated on read or at checkpoints
```

- **Writes are small patches**, for example `add_decision(...)` or `set_my_state(...)`: tens to a few hundred tokens instead of about 2,000.
- **The service merges by appending.** There are no Stale-update retries and no AI merge, and the writer never has to read teammates' content.
- **Decisions and Dead ends are never paraphrased again.** That solves the drift problem (P2).
- **Provenance is kept per entry**, which fixes the authorship laundering in P7.
- The readable "Handoff" becomes a **view**, generated when someone picks the Work Item up (by the reader's AI or one service-side model). It can be as long or short as the reader needs.

### 4.2 Draft continuously, publish at checkpoints

- **Private draft**: hooks or the AI add entries as work goes on. Only the author can see them.
- **Publish triggers:**
  - commit or PR, via a hook in tools that have one
  - session end or Stop hook
  - an explicit "hand this off" command
  - inactivity (for example, the draft auto-publishes after 2 hours unless discarded)
- **One quick review step** before publishing ("Publish these 6 entries? [y / edit / discard]"). It's optional where the team accepts the risk, but it's the default for client Projects.

This is how Anthropic's long-running agent harnesses work: a structured handoff at each context reset. It is also the default in Entire CLI, which by default creates a checkpoint at each commit and offers a checkpoint after every response as an option.

### 4.3 Pick-up: metadata goes out automatically, content on request

When a session binds to a Work Item, the service returns a one-line notice: who last worked on it, when, and how many open questions. The full content loads only on request, as structured entries wrapped in untrusted-content markers. This solves "users have to know a Handoff exists" (ADR-0008) without the automatic loading in P3.

### 4.4 Anchor to existing systems

- **Work Item = tracker issue** when one exists. Inherit membership from Entra groups, the tracker or the repo.
- **Rules come from the server** (MCP `instructions`, tool descriptions), not from each user's custom instructions.
- **Per-Project policy**: allowed AI clients, retention period, whether review before publishing is required.

---

## 5. Other approaches seen in the market

| Approach | Examples | What it solves | What it doesn't | Fit |
|---|---|---|---|---|
| Tracker-native agent sessions | Linear Agent Sessions/Activity; Jira agent assignment and Teamwork Graph | Work Item identity, permissions, status, people already work there | Tied to a vendor; less control over format; your client tracker may not be yours | **Strong for coding work with tickets.** Integrate rather than compete. |
| Repo-native memory | GitHub Copilot Memory (facts with citations, checked against the branch, 28-day expiry); AGENTS.md (now under the Linux Foundation's Agentic AI Foundation) | Durable *facts and conventions* about a repo, shared across agents | Not a handoff of the story of a Work Item; Copilot Memory is Copilot-only | Borrow **citation checking** and **expiry**. Use AGENTS.md for "agent setup," which you put out of scope. |
| Session capture in git | Entire CLI (sessions saved alongside commits on a separate branch; checkpoints at commit by default) | Exact provenance of how code was written; works across several coding agents | Stores transcripts, which ADR-0001 rejects; public repos expose them; Purge means rewriting git | Good reference for **checkpoint triggers and hooks**, not for the storage model |
| Generic MCP memory servers | Zep, Mem0, Basic Memory and others | Cross-tool fact memory; fast to adopt | Facts or graphs rather than Work Item handoffs; evidence of reliable team use is thin; vendor data residency | Consider only if you narrow the goal to "shared facts" |
| Build your own (this design) | — | Exact fit, Ness-hosted, works with any tool | Full build plus run cost; the issues above | Valid, **with the changes in section 4** |

The design's real advantage over all of these is that it is **neutral across tools and works for Work Items without a ticket, hosted by Ness**. Keep that, but borrow the patch/entry model, checkpoint triggers, citation checking and tracker anchoring from the others.

---

## 6. Recommended next steps

1. **Downgrade ADR-0002, 0003 and 0005 to Proposed.** Write one new ADR for the entry/patch model (4.1) and one for draft-then-checkpoint publishing (4.2).
2. **Run a 1–2 week spike** with 3–4 people on two real Work Items in Claude Code (hook), Cursor and ChatGPT Business. Measure the three numbers in P12.
3. **Decide the ADR-0013 owner** and confirm that Entra OAuth works with the target MCP clients before writing more service code.
4. **Bring in legal/DPO** on retention, per-turn activity logging and per-client AI-tool restrictions.
5. **Decide whether v1 is coding-only.** If so, anchor Work Items to Jira/ADO/Linear issues and git branches from day one.

---

## Sources

- Anthropic, [Effective harnesses for long-running agents](https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents) and [Harness design for long-running apps](https://www.anthropic.com/engineering/harness-design-long-running-apps)
- OWASP, [MCP Top 10 – MCP10:2025 Context Injection & Over-Sharing](https://owasp.org/www-project-mcp-top-10/2025/MCP10-2025%E2%80%93ContextInjection%26OverSharing)
- [Are AI-assisted development tools immune to prompt injection?](https://arxiv.org/html/2603.21642) (arXiv); [tool poisoning across MCP clients](https://arxiv.org/html/2603.22489v1) (arXiv)
- [LLM as a Broken Telephone: Iterative Generation Distorts Information](https://arxiv.org/pdf/2502.20258) (arXiv); [Markovian generation chains](https://arxiv.org/html/2603.11228v1) (arXiv)
- [A Comparative Study of Software Secrets Reporting by Secret Detection Tools](https://arxiv.org/html/2307.00714v1) (gitleaks recall and precision); [Presidio FAQ](https://microsoft.github.io/presidio/faq/)
- OpenAI, [ChatGPT developer mode](https://developers.openai.com/api/docs/guides/developer-mode) and [custom MCP server guide](https://developers.openai.com/api/docs/guides/custom-mcp-server); community reports: [tools disappear after the first turn](https://community.openai.com/t/custom-mcp-app-tool-namespace-disappears-after-the-first-conversation-turn-in-chatgpt-developer-mode/1390256); plan limits per [Boomi's setup notes](https://help.boomi.com/docs/Atomsphere/Platform/Connect_chatgpt_setup)
- MCP, [2025-11-25 changelog](https://modelcontextprotocol.io/specification/2025-11-25/changelog)
- Linear, [Agent interaction SDK](https://linear.app/developers/agent-interaction); Atlassian, [Using Jira for agentic engineering](https://www.atlassian.com/software/jira/guides/agentic-engineering/overview)
- GitHub, [Copilot Memory docs](https://docs.github.com/en/copilot/concepts/agents/copilot-memory) and [Building an agentic memory system for GitHub Copilot](https://github.blog/ai-and-ml/github-copilot/building-an-agentic-memory-system-for-github-copilot/)
- [Entire CLI checkpoints](https://docs.entire.io/cli/checkpoints); [Agentic AI Foundation / AGENTS.md](https://openai.com/index/agentic-ai-foundation/)
- Survey of team MCP memory servers: [Unblocked](https://getunblocked.com/answers/team-memory-mcp-server-not-one-developer/), [Zep](https://blog.getzep.com/agent-memory-mcp/), [Cursor forum thread](https://forum.cursor.com/t/how-are-people-handling-context-across-different-ai-coding-tools/159891)

*Figures for tokens and latency in P1 are rough estimates from typical generation speeds (about 1.3 tokens per word, 50–150 output tokens per second). Measure them in the spike.*
