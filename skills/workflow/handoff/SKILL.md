---
name: handoff
description: >-
  Creates or resumes an explicit cross-agent handoff note for switching
  mid-task between Claude Code, Antigravity, and OpenCode2. Only use when the
  user explicitly asks to write or resume a handoff.
---

# Explicit Cross-Agent Handoff

Use this skill to transfer task context cleanly between **Claude Code**, **Antigravity**, and **OpenCode2**.

> **Important:** Never create, update, or overwrite a handoff file automatically during normal turns. Only run this workflow when the user explicitly requests a handoff or asks to resume from one.

## Choosing the Target Location

Confirm or infer which scope the user wants:

- **Local (repo / folder scope):** `.agents/HANDOFF.md` relative to the git repository root (or the current working directory if not inside a git repo).
- **Global (user scope):** `~/.local/share/agents/handoff.md`.
- **Custom path:** Use the exact file path if the user explicitly specified one.

If the user did not specify local vs. global when writing a handoff, ask briefly before writing. When resuming and no scope is specified, check `.agents/HANDOFF.md` first, then `~/.local/share/agents/handoff.md`.

## Writing a Handoff

1. Ensure the parent directory exists (`mkdir -p`).
2. Write a concise, factual snapshot using the template below.
3. Report the exact file path written and any uncommitted changes remaining.

```markdown
# Agent Handoff

- **Updated:** YYYY-MM-DD
- **From Agent:** <claude | antigravity | opencode>
- **Scope:** <local | global>
- **Working Directory / Repo:** <path>
- **Branch / Commit:** <branch @ short-sha, or n/a>

## Goal

<One or two sentences describing the user's objective.>

## Current State

<What is done, what is in progress, and current git status / key findings.>

## Key Decisions and Rationales

- <Decision> — <Why it was chosen>

## Modified / Relevant Files

- `<path>` — <brief note>

## Open Questions / Blockers

- <Item or "None">

## Exact Next Steps

1. <First concrete action to take>
2. <Second action>

## Verification Commands

- `<command>` — <last observed result or "not run yet">
```

## Resuming from a Handoff

1. Read the chosen handoff file completely.
2. Summarize the goal, current state, and next steps briefly to the user.
3. Re-check key facts in the workspace (e.g., `git status`, referenced files) before making edits in case files changed since the handoff was written.
4. Continue from **Exact Next Steps**. Do not delete the handoff file unless the user asks you to.
