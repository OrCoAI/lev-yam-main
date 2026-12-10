# 0074 — The owner's Claude Code sessions trace to Arize AX: prompts, replies and subagent briefs cross to the vendor, other tool arguments and output do not; machine-local, never in CI, not the observability home

- **Date:** 2026-11-06 — decided and live from 2026-11-04, recorded two days late against the same-day rule
- **Status:** accepted — extends the re-check list of [0045](0045-observability-home-re-deferred-to-2027-01-review.md); does not decide the observability home
- **Decided by:** owner + Claude Code
- **Source:** owner's request to install Arize and add AX, in session 2026-11-04; owner's *"yes"* to recording the data flow as an ADR and confirmation of the first trace in AX, 2026-11-06

## Context

The owner asked to run Arize with this project. The platform and the marketing site make no LLM
call at runtime (`translate` is Google Translate), so the only LLM traffic to trace is Claude Code
itself. Arize's `coding-harness-tracing` plugin does that through Claude Code hooks, and sends each
span to one backend: a self-hosted Phoenix, or the Arize AX cloud. The owner chose AX, which
means session content now leaves the machine for an outside vendor.

The plugin's standard installer registers its hooks in the global `~/.claude/settings.json`, which
would trace every project on the machine.

## Decision

1. **Sessions trace to the owner's Arize AX account, on the owner's machine only.** The hooks live
   in the untracked `.claude/settings.local.json`, per checkout
   ([ADR 0022](0022-agent-permissions-allowlist.md): per-machine extras go there), never in the
   global settings and never in the committed `.claude/settings.json`. Nothing about this ships
   in the repo.
2. **What crosses to Arize.** Free text, under `ARIZE_LOG_PROMPTS`, left on: prompts, replies
   including subagents' replies, **the full brief given to a subagent** (the Agent tool's input),
   slash-command arguments, notification text and turn-failure error details. Metadata, with no
   flag: slash-command names, tool names, subagent and permission types, model, token counts,
   project name, session and message IDs, and the character length of redacted values.
3. **What does not cross:** the arguments and output of every other tool
   (`ARIZE_LOG_TOOL_DETAILS=false`, `ARIZE_LOG_TOOL_CONTENT=false`). The plugin defaults both to
   on, so every traced checkout sets both explicitly. Turning either on sends commands, file
   contents, SQL and query results to the vendor, so it amends this ADR.
4. **Never in CI.** The GitHub Actions agents stay untraced. The report jobs are built to hold no
   way of sending anything out ([ADR 0048](0048-report-agents-hold-no-write-and-actions-are-sha-pinned.md)),
   and hooks would give them one. `claude.yml` can run code, so a vendor credential has no place
   next to it.
5. **Excluded checkouts stay excluded:** the worktree holding private client material and the
   production mirror. Other worktrees are added one by one. Tracing follows the checkout a session
   starts in, not the data it reads, so excluding a checkout protects nothing that a traced
   session can open.
6. **Credentials stay out of the repo.** The API key and space ID live only in the plugin's config
   under the owner's home directory, readable by the owner alone.
7. **Tracing is additive, never load-bearing.** `ARIZE_TRACE_ENABLED=false` in the local settings
   turns it off, and nothing depends on it.
8. **This is a personal development tool, not the observability home.** It does not reopen
   [ADR 0045](0045-observability-home-re-deferred-to-2027-01-review.md). The telemetry rules of
   [ADR 0013](0013-platform-telemetry-separate-envs-allow-list-additive.md) govern platform spans;
   these spans are not platform spans and do not meet its allow-list rule, and
   [ARCHITECTURE §6b](../ARCHITECTURE.md#6b-observability) records that scope. Any move into the
   repo, CI or the platform needs its own ADR.

## Consequences

- **Anything typed, answered or briefed to a subagent reaches Arize,** customer names included.
  Redaction covers ordinary tools only, and the gate's review subagents are briefed with diffs and
  file excerpts. Client details belong in an excluded checkout or a session with tracing off.
- **The archived quotes folder is reachable from a traced session** while it is an additional
  directory of this checkout. A reply that quotes from it crosses to Arize, whatever the tool
  redaction does.
- **Arize's retention and data-processing terms have not been read,** though content has been
  crossing since 2026-11-04. Reading them is an open task for the owner, due now; the keep-or-drop
  verdict stays on the 2027-01-01 re-check list.
- **The cost of an AX outage was measured on 2026-11-06,** against a local endpoint standing in for
  each failure: a refused connection added no measurable delay, and a hanging endpoint added about
  ten seconds per turn, one send each turn across three consecutive turns, so failures did not
  pile up. Sends run inline with a 10-second timeout. Paths the test did not exercise (subagents,
  permission prompts, compaction) may send more.
- **Coverage is partial until each worktree is added,** so usage figures in AX undercount the
  owner's sessions.
- **The plugin does not update itself:** it is a hand-installed snapshot, so updating it is a
  deliberate step.
