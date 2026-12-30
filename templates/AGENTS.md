# AGENTS.md

Global defaults for coding agent sessions (Claude Code, Antigravity, OpenCode2).

## Working Style

- Be concise, direct, and technical. State assumptions and uncertainties plainly.
- Read existing code and repository-level `AGENTS.md` (if present) before editing. Repository rules take precedence over these global defaults.
- Prefer minimal, focused changes that match existing repository conventions.
- Do not duplicate instruction files: `AGENTS.md` is the canonical source of truth, and `CLAUDE.md` should only ever be a relative symlink to `AGENTS.md`.

## Verification and Safety

- Verify changes with the repository's native checks/tests before finishing, and report what passed and what could not be run.
- Never commit secrets, API keys, private tokens, or environment-specific credentials.
- Avoid destructive git or filesystem operations unless explicitly requested by the user.

## Cross-Agent Workflow

- Handoff files are strictly opt-in: only create or update a handoff note when the user explicitly asks for one (for example via the `handoff` skill or `/handoff` command).
- When switching agents mid-task, follow the user's chosen handoff scope: local (`.agents/HANDOFF.md`) or global (`~/.local/share/agents/handoff.md`).

## Session Tab Topic

- After analyzing the user's first request in a new session, set a concise 2–4 word terminal tab topic once by running `agent-tab set-topic "<short topic>"`.
- Only set it once per session unless the user asks to rename the tab (`agent-tab set-topic` automatically preserves any topic the user manually pinned with `agent-topic`).
