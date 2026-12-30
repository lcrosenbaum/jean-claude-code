Use the `handoff` skill to explicitly create or resume a cross-agent handoff note.

Target argument (optional): $ARGUMENTS

- If the argument is `local` (or asks to save in this repo/folder), use `.agents/HANDOFF.md` in the repository root or current working directory.
- If the argument is `global`, use `~/.local/share/agents/handoff.md`.
- If the argument starts with `resume`, read the existing handoff note (checking `.agents/HANDOFF.md` then `~/.local/share/agents/handoff.md` unless a scope/path is specified), verify workspace state, and continue from its next steps.
- If no target scope is provided, ask the user whether to target `local` or `global`.
