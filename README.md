# jean-claude-code

Standalone Nix flake providing a unified Home Manager `agents` module and bundled skills library for smooth switching between **Claude Code**, **Antigravity**, and **OpenCode2** across NixOS-WSL and macOS (`nix-darwin` + Home Manager).

Codex and other agents are intentionally out of scope.

## Features

- **Single Home Manager module (`programs.agents`)** enabling Claude Code, Antigravity, and OpenCode2 by default with per-agent enable flags and nullable `package` overrides.
- **Single source of truth for instructions**: one canonical global `AGENTS.md` derivation symlinked to `~/.claude/CLAUDE.md`, `~/.gemini/config/AGENTS.md`, and `~/.config/opencode/AGENTS.md` (zero copies), plus `agents-link-claude` for repository-level `CLAUDE.md -> AGENTS.md`.
- **Automatic `agent-skills-nix` integration**: activates [`Kyure-A/agent-skills-nix`](https://github.com/Kyure-A/agent-skills-nix) for whichever agents are enabled (explicitly targeting `$HOME/.gemini/config/skills` for Antigravity) and registers bundled skills under `skills/` (including the explicit-only `handoff` skill).
- **Shared MCP servers & custom commands**: define once in `programs.agents.mcpServers` and `programs.agents.commands` and project natively into all three agents (including remote HTTP `headers` and Antigravity skill/command deduplication). Supports runtime secret injection without putting credentials into `/nix/store` via `envFiles`, `headersFile`, `secretEnv`, and `secretHeaders` (compatible with `sops-nix` paths and optional prefixes such as `"Bearer "`).
- **Mutable settings merging with pruning**: merges declared JSON overlays into `~/.claude/settings.json`, `~/.claude.json`, `~/.gemini/config/hooks.json`, `~/.gemini/config/mcp_config.json`, and `~/.config/opencode/opencode.json` on activation without breaking runtime writes, and tracks managed keys under `~/.local/state/jean-claude-code/managed/` so removed settings, hooks, and MCP servers are pruned automatically.
- **Terminal tab topic & live status hooks**: minimal `<symbol> <topic>` titles (`⏳` working / `🛑` waiting for any input) — starts with the repo/directory name, then agents automatically summarize a 2–4 word topic once via `agent-tab set-topic` after analyzing the first request (`agent-topic <topic>` pins a manual title that auto-titling never overwrites; `agent-topic --clear` resets), clean restore on exit, NixOS `PS1` title stripping so prompts never clobber topics, and automatic `$TMUX` DCS passthrough (`allow-passthrough on`).
- **Auto-mode CLI wrappers**: wraps `agy` (`--mode auto`), `claude` (`--permission-mode auto`), and `opencode` (`--auto`) with configurable `programs.agents.autoMode`, per-agent `autoMode`, and `defaultArgs`—automatically skipped for subcommands, `--help`/`--version`, and explicit mode overrides.

## Integration

### Flake Input (NixOS or `nix-darwin`)

```nix
inputs = {
  jean-claude-code = {
    url = "github:lcrosenbaum/jean-claude-code";
    inputs.nixpkgs.follows = "nixpkgs";
    inputs.home-manager.follows = "home-manager";
  };
};
```

### Home Manager Module

```nix
{ inputs, ... }:
{
  imports = [
    inputs.jean-claude-code.homeManagerModules.default
  ];

  programs.agents = {
    enable = true;
    # All three agents default to true using standard nixpkgs packages:
    # claude.enable = true;
    # antigravity.enable = true;
    # opencode.enable = true;
  };
}
```

### Optional `tmux` Setting

When `programs.tmux.enable = true`, `allow-passthrough on` is added automatically (and `agent-tab` also runs `tmux set -p allow-passthrough on` per pane). If you manage `tmux` outside Home Manager, add:

```tmux
set -g allow-passthrough on
```

## Helper Commands

- `agent-topic <topic>` — Rename the active session's tab topic while keeping its current status symbol (`agent-topic --clear` resets to the directory title).
- `agents-link-claude [--link|--if-exists|--init|--install-hook] [dir]` — Keep repository `CLAUDE.md` symlinked to `AGENTS.md` without overwriting regular files.

## Verification & Requirements (StrictDoc)

Run the full check suite (StrictDoc validation, `shellcheck`, script unit tests, skill frontmatter checks, and Home Manager module evaluation tests):

```bash
nix flake check
```

Requirements, constraints, rationales, and traceability live in [strictdoc.toml](strictdoc.toml) and [docs/requirements/](docs/requirements/):

- `00_vision_and_scope.sdoc` — Stakeholder goals (`GOAL-*`) and constraints (`CONS-*`)
- `01_architecture_and_packaging.sdoc` — Flake exports, options, packaging, and mutability (`REQ-ARCH-*`)
- `02_instructions_and_extensions.sdoc` — `AGENTS.md`/`CLAUDE.md` linking, `agent-skills-nix`, skills, handoff, MCP, commands (`REQ-EXT-*`)
- `03_terminal_tab_and_hooks.sdoc` — Terminal tab topic, status icons, `tmux` passthrough, and lifecycle hooks (`REQ-TERM-*`)
- `04_verification_and_quality.sdoc` — `nix flake check`, StrictDoc validation, governance, and privacy hygiene (`REQ-QA-*`)

To export the HTML requirements site locally:

```bash
nix run nixpkgs#strictdoc -- export --formats=html --output-dir=output .
```

See [AGENTS.md](AGENTS.md) for contributor and coding-agent guidelines (`CLAUDE.md` is a symlink to `AGENTS.md`).
