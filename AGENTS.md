# AGENTS.md

## Repository Purpose

`jean-claude-code` is a standalone Nix flake providing a unified Home Manager `agents` module and bundled skills library for smooth switching between **Claude Code**, **Antigravity**, and **OpenCode2** across personal NixOS-WSL and work macOS (`nix-darwin` + Home Manager) environments.

Codex and other coding agents are explicitly out of scope (see `CONS-001`).

## Single Source of Truth for Instructions

- **`AGENTS.md` is the canonical instruction file.**
- **`CLAUDE.md` must only ever be a relative symlink to `AGENTS.md` (`CLAUDE.md -> AGENTS.md`), never a copied regular file.**

## Requirements Governance (StrictDoc)

> **Mandatory rule:** Every change to features, defaults, module options, hooks, or behavioral invariants in `jean-claude-code` **must** update the corresponding StrictDoc requirements under `docs/requirements/` in the same change set. Do not treat a task as complete until code, requirements, and checks agree.

The canonical specification lives in `strictdoc.toml` and `docs/requirements/*.sdoc`:

- `00_vision_and_scope.sdoc` (`JCC-VISION`): stakeholder goals (`GOAL-*`) and constraints (`CONS-*`).
- `01_architecture_and_packaging.sdoc` (`JCC-ARCH`): flake interface, module options, packaging, platform support, and mutable settings strategy (`REQ-ARCH-*`).
- `02_instructions_and_extensions.sdoc` (`JCC-EXT`): global/repo `AGENTS.md` linking, `agent-skills-nix`, bundled skills, explicit handoff, MCP servers, and custom commands (`REQ-EXT-*`).
- `03_terminal_tab_and_hooks.sdoc` (`JCC-TERM`): terminal tab topic, status symbols, and lifecycle hooks (`REQ-TERM-*`).
- `04_verification_and_quality.sdoc` (`JCC-QA`): `nix flake check`, StrictDoc checks, governance, and privacy hygiene (`REQ-QA-*`).

## Mandatory Definition of Done

1. Read the relevant `.sdoc` files under `docs/requirements/` before editing and honor their `STATEMENT`, `RATIONALE`, and linked `CONS-*` constraints.
2. Add or update the corresponding `STATEMENT`, `RATIONALE`, and `RELATIONS` in `docs/requirements/*.sdoc` in the same change set whenever features, defaults, options, or behavioral invariants change.
3. Keep `@relation(REQ-..., scope=file)` annotations in source files synchronized with the requirements they implement.
4. Run `nix flake check` (validates StrictDoc export, `shellcheck`, script unit tests, skill frontmatter, and Home Manager evaluation) before finishing.
5. Keep `CLAUDE.md` strictly as a relative symlink to `AGENTS.md` (`CLAUDE.md -> AGENTS.md`), and keep this repository free of secrets, personal tokens, private hostnames, and hard references to private `nixos-config`.

## StrictDoc Conventions

- Use StrictDoc's **default built-in grammar** (do not add `[GRAMMAR]` blocks unless explicitly required).
- Keep zero leading indentation on `[DOCUMENT]`, `[[SECTION]]`, `[[/SECTION]]`, `[TEXT]`, `[REQUIREMENT]`, and `- TYPE: Parent`.
- Use `[TEXT]` with `STATEMENT: >>> ... <<<` for prose (never `[FREETEXT]`).
- Follow this exact field order inside every `[REQUIREMENT]` block:
  1. `UID:` (globally unique)
  2. `STATUS:` (`Active` or `Draft`)
  3. `TAGS:` (comma-separated lowercase tags)
  4. `TITLE:` (single-line title)
  5. `STATEMENT:` (`>>>` ... `<<<`)
  6. `RATIONALE:` (`>>>` ... `<<<`)
  7. `COMMENT:` (optional, `>>>` ... `<<<`)
  8. `RELATIONS:` (optional, last, using `- TYPE: Parent` / `  VALUE: <UID>`)
- Validate changes with:
  ```bash
  strictdoc export --formats=html --output-dir=output .
  ```
  (Or `nix run nixpkgs#strictdoc -- export --formats=html --output-dir=output .`.)
