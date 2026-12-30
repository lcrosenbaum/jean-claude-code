# AGENTS.md

## Repository Purpose

`jean-claude-code` is a standalone Nix flake providing a unified Home Manager `agents` module and bundled skills library for smooth switching between **Claude Code**, **Antigravity**, and **OpenCode2** across personal NixOS-WSL and work macOS (`nix-darwin` + Home Manager) environments.

Codex and other coding agents are explicitly out of scope (see `CONS-001`).

## Single Source of Truth for Instructions

- **`AGENTS.md` is the canonical instruction file.**
- **`CLAUDE.md` must only ever be a relative symlink to `AGENTS.md` (`CLAUDE.md -> AGENTS.md`), never a copied regular file.**

## Requirements Governance (StrictDoc)

The canonical specification lives in `strictdoc.toml` and `docs/requirements/*.sdoc`:

- `00_vision_and_scope.sdoc` (`JCC-VISION`): stakeholder goals (`GOAL-*`) and constraints (`CONS-*`).
- `01_architecture_and_packaging.sdoc` (`JCC-ARCH`): flake interface, module options, packaging, platform support, and mutable settings strategy (`REQ-ARCH-*`).
- `02_instructions_and_extensions.sdoc` (`JCC-EXT`): global/repo `AGENTS.md` linking, `agent-skills-nix`, bundled skills, explicit handoff, MCP servers, and custom commands (`REQ-EXT-*`).
- `03_terminal_tab_and_hooks.sdoc` (`JCC-TERM`): terminal tab topic, status symbols, and lifecycle hooks (`REQ-TERM-*`).
- `04_verification_and_quality.sdoc` (`JCC-QA`): `nix flake check`, StrictDoc checks, governance, and privacy hygiene (`REQ-QA-*`).

Before implementing features or changing behavior:

1. Read the relevant `.sdoc` files under `docs/requirements/` and honor their `STATEMENT`, `RATIONALE`, and linked `CONS-*` constraints.
2. When scope, design, or behavior changes, update the affected `.sdoc` files in the same change set so requirements and rationales stay synchronized.
3. As source files are added, annotate them with StrictDoc traceability markers (`@relation(...)`) where appropriate.
4. Keep this repository free of secrets, personal tokens, private hostnames, and hard references to private `nixos-config`.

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
