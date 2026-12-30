# @relation(REQ-ARCH-001, scope=file)
# @relation(REQ-QA-001, scope=file)
# @relation(REQ-QA-002, scope=file)
{
  description = "Unified Home Manager agents module for Claude Code, Antigravity, and OpenCode2";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    agent-skills-nix = {
      url = "github:Kyure-A/agent-skills-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, home-manager, agent-skills-nix }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
        "x86_64-darwin"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      agentsModule = import ./modules/home/agents.nix {
        inherit agent-skills-nix;
        flakeRoot = self;
      };
    in
    {
      homeManagerModules = {
        agents = agentsModule;
        default = agentsModule;
      };

      skills = ./skills;

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = with pkgs; [
            strictdoc
            jq
            shellcheck
          ];

          shellHook = ''
            echo "jean-claude-code dev shell ready (strictdoc, jq, shellcheck)"
          '';
        };
      });

      checks = forAllSystems (pkgs:
        let
          lib = pkgs.lib;

          mkHmEval = name: extraConfig:
            let
              hm = home-manager.lib.homeManagerConfiguration {
                inherit pkgs;
                modules = [
                  self.homeManagerModules.default
                  {
                    home.username = "testuser";
                    home.homeDirectory = if pkgs.stdenv.hostPlatform.isDarwin then "/Users/testuser" else "/home/testuser";
                    home.stateVersion = "25.05";
                    programs.bash.enable = true;
                    programs.tmux.enable = true;
                  }
                  extraConfig
                ];
              };
            in
            hm;

          allEnabled = mkHmEval "all-enabled" {
            programs.agents = {
              enable = true;
              claude.package = pkgs.emptyDirectory;
              antigravity.package = pkgs.emptyDirectory;
              opencode.package = pkgs.emptyDirectory;
              commands = {
                handoff = {
                  description = "Create or resume an explicit cross-agent handoff note (local or global).";
                  prompt = builtins.readFile ./commands/handoff.md;
                };
                review = {
                  description = "Review changes";
                  prompt = "Review current changes.";
                };
              };
              mcpServers.example = {
                command = "echo";
                args = [ "hello" ];
                env.EXAMPLE = "1";
                envFiles = [ "/run/secrets/example.env" ];
                secretEnv.API_KEY = "/run/secrets/api-key";
              };
              mcpServers.remote = {
                url = "https://example.invalid/mcp";
                headers."X-Custom" = "val";
                headersFile = "/run/secrets/extra-headers.json";
                secretHeaders.Authorization = {
                  file = "/run/secrets/mcp-token";
                  prefix = "Bearer ";
                };
              };
            };
          };

          selective = mkHmEval "selective" {
            programs.agents = {
              enable = true;
              claude.enable = true;
              claude.package = pkgs.emptyDirectory;
              antigravity.enable = false;
              opencode.enable = false;
            };
          };

          externalNoTerminal = mkHmEval "external-no-terminal" {
            programs.agents = {
              enable = true;
              claude.enable = true;
              claude.package = null;
              antigravity.enable = false;
              opencode.enable = false;
              terminal.enable = false;
            };
          };

          zshEnabled = mkHmEval "zsh-enabled" {
            programs.bash.enable = lib.mkForce false;
            programs.zsh.enable = true;
            programs.agents = {
              enable = true;
              claude.package = null;
              antigravity.package = pkgs.emptyDirectory;
              opencode.package = pkgs.emptyDirectory;
            };
          };

          assertTrue = cond: msg:
            if cond then true else throw "Assertion failed: ${msg}";

          allEnabledCfg = allEnabled.config;
          selectiveCfg = selective.config;

          canonicalSrc = allEnabledCfg.home.file.".config/agents/AGENTS.md".source;

          allEnabledOk = builtins.all (x: x) [
            (assertTrue (allEnabledCfg.home.file.".claude/CLAUDE.md".source == canonicalSrc)
              "claude CLAUDE.md must symlink to the exact same canonical AGENTS.md")
            (assertTrue (allEnabledCfg.home.file.".gemini/config/AGENTS.md".source == canonicalSrc)
              "antigravity AGENTS.md must symlink to the exact same canonical AGENTS.md")
            (assertTrue (allEnabledCfg.home.file.".config/opencode/AGENTS.md".source == canonicalSrc)
              "opencode AGENTS.md must symlink to the exact same canonical AGENTS.md")
            (assertTrue allEnabledCfg.programs.agent-skills.enable
              "programs.agent-skills must be enabled")
            (assertTrue allEnabledCfg.programs.agent-skills.targets.claude.enable
              "agent-skills claude target must be enabled")
            (assertTrue allEnabledCfg.programs.agent-skills.targets.antigravity.enable
              "agent-skills antigravity target must be enabled")
            (assertTrue allEnabledCfg.programs.agent-skills.targets.opencode.enable
              "agent-skills opencode target must be enabled")
            (assertTrue (allEnabledCfg.programs.agent-skills.targets.antigravity.dest == "$HOME/.gemini/config/skills")
              "agent-skills antigravity dest must target $HOME/.gemini/config/skills")
            (assertTrue (builtins.hasAttr "jcc-workflow" allEnabledCfg.programs.agent-skills.sources)
              "bundled jcc-workflow skills source must be registered")
            (assertTrue (builtins.elem "handoff" allEnabledCfg.programs.agent-skills.skills.enable)
              "bundled handoff skill must be enabled")
            (assertTrue (allEnabledCfg.home.file ? ".claude/commands/handoff.md")
              "claude handoff command must be deployed")
            (assertTrue (allEnabledCfg.home.file ? ".claude/commands/review.md")
              "claude review command must be deployed")
            (assertTrue (!(allEnabledCfg.home.file ? ".gemini/config/plugins/jcc-commands/skills/handoff/SKILL.md"))
              "antigravity must not duplicate enabled handoff skill into plugin commands")
            (assertTrue (allEnabledCfg.home.file ? ".gemini/config/plugins/jcc-commands/skills/review/SKILL.md")
              "antigravity non-skill review command plugin skill must be deployed")
            (assertTrue (allEnabledCfg.home.file ? ".config/opencode/commands/handoff.md")
              "opencode handoff command must be deployed")
            (assertTrue (allEnabledCfg.home.file ? ".config/opencode/commands/review.md")
              "opencode review command must be deployed")
            (assertTrue (allEnabledCfg.home.file ? ".config/opencode/plugins/jcc-tab-title.js")
              "opencode tab-title plugin must be deployed")
            (assertTrue (allEnabledCfg.home.activation ? jccClaudeSettings)
              "jccClaudeSettings activation script must be registered")
            (assertTrue (allEnabledCfg.home.activation ? jccClaudeMcp)
              "jccClaudeMcp activation script must be registered")
            (assertTrue (lib.hasInfix "--manifest" allEnabledCfg.home.activation.jccClaudeMcp.data)
              "jccClaudeMcp must pass --manifest")
            (assertTrue (lib.hasInfix "--secrets-spec" allEnabledCfg.home.activation.jccClaudeMcp.data)
              "jccClaudeMcp must pass --secrets-spec")
            (assertTrue (allEnabledCfg.home.activation ? jccAntigravityHooks)
              "jccAntigravityHooks activation script must be registered")
            (assertTrue (allEnabledCfg.home.activation ? jccAntigravityMcp)
              "jccAntigravityMcp activation script must be registered")
            (assertTrue (lib.hasInfix "--manifest" allEnabledCfg.home.activation.jccAntigravityMcp.data)
              "jccAntigravityMcp must pass --manifest")
            (assertTrue (lib.hasInfix "--secrets-spec" allEnabledCfg.home.activation.jccAntigravityMcp.data)
              "jccAntigravityMcp must pass --secrets-spec")
            (assertTrue (allEnabledCfg.home.activation ? jccOpencodeSettings)
              "jccOpencodeSettings activation script must be registered")
            (assertTrue (lib.hasInfix "--manifest" allEnabledCfg.home.activation.jccOpencodeSettings.data)
              "jccOpencodeSettings must pass --manifest")
            (assertTrue (lib.hasInfix "--secrets-spec" allEnabledCfg.home.activation.jccOpencodeSettings.data)
              "jccOpencodeSettings must pass --secrets-spec")
            (assertTrue (allEnabledCfg.home.file.".claude/CLAUDE.md".enable)
              "claude CLAUDE.md must be enabled")
            (assertTrue allEnabledCfg.programs.agents.autoMode
              "programs.agents.autoMode must default to true")
            (assertTrue (allEnabledCfg.home.activation ? jccPrepareSkillsDirs)
              "jccPrepareSkillsDirs activation script must be registered")
            (assertTrue (lib.hasInfix "allow-passthrough on" allEnabledCfg.programs.tmux.extraConfig)
              "tmux extraConfig must enable allow-passthrough on")
            (assertTrue (lib.any (p: (p.name or "") == "claude-jcc-wrapped") allEnabledCfg.home.packages)
              "wrapped claude package must be installed")
            (assertTrue (lib.any (p: (p.name or "") == "agy-jcc-wrapped") allEnabledCfg.home.packages)
              "wrapped agy package must be installed")
            (assertTrue (lib.any (p: (p.name or "") == "opencode-jcc-wrapped") allEnabledCfg.home.packages)
              "wrapped opencode package must be installed")
          ];

          selectiveOk = builtins.all (x: x) [
            (assertTrue (selectiveCfg.home.file ? ".claude/CLAUDE.md")
              "claude CLAUDE.md must exist in selective mode")
            (assertTrue (!(selectiveCfg.home.file ? ".gemini/config/AGENTS.md"))
              "antigravity AGENTS.md must not exist when disabled")
            (assertTrue (!(selectiveCfg.home.file ? ".config/opencode/AGENTS.md"))
              "opencode AGENTS.md must not exist when disabled")
            (assertTrue (!(selectiveCfg.home.file ? ".gemini/config/plugins/jcc-commands/skills/handoff/SKILL.md"))
              "antigravity plugin commands must not exist when disabled")
            (assertTrue (!(selectiveCfg.home.file ? ".config/opencode/commands/handoff.md"))
              "opencode commands must not exist when disabled")
            (assertTrue (!(selectiveCfg.home.file ? ".config/opencode/plugins/jcc-tab-title.js"))
              "opencode plugin must not exist when disabled")
            (assertTrue selectiveCfg.programs.agent-skills.targets.claude.enable
              "agent-skills claude target must remain enabled")
            (assertTrue (!selectiveCfg.programs.agent-skills.targets.antigravity.enable)
              "agent-skills antigravity target must be disabled")
            (assertTrue (!selectiveCfg.programs.agent-skills.targets.opencode.enable)
              "agent-skills opencode target must be disabled")
            (assertTrue (lib.hasInfix "jcc-agent-wrap" externalNoTerminal.config.programs.bash.initExtra)
              "external package=null wrapper must still be defined when terminal.enable = false")
            (assertTrue (lib.hasInfix "--auto-mode 1 --tab-enable 0" externalNoTerminal.config.programs.bash.initExtra)
              "external wrapper must pass --tab-enable 0 when terminal.enable = false")
            (assertTrue (!(lib.hasInfix "_jcc_prompt_title" externalNoTerminal.config.programs.bash.initExtra))
              "prompt title helper must not be added when terminal.enable = false")
          ];

          zshCfg = zshEnabled.config;
          zshOk = builtins.all (x: x) [
            (assertTrue (lib.hasInfix "add-zsh-hook precmd _jcc_prompt_title" zshCfg.programs.zsh.initContent)
              "zsh initContent must register _jcc_prompt_title precmd hook")
            (assertTrue (lib.hasInfix "agent-topic()" zshCfg.programs.zsh.initContent)
              "zsh initContent must define agent-topic()")
            (assertTrue (lib.hasInfix "jcc-agent-wrap" zshCfg.programs.zsh.initContent)
              "zsh initContent must define external wrapper for claude.package = null")
          ];

          secretPattern = lib.concatStringsSep "|" [
            ("-----BEGIN " + "[A-Z ]*PRIVATE KEY-----")
            ("gh" + "p_[A-Za-z0-9]{20,}")
            ("github_" + "pat_[A-Za-z0-9_]{20,}")
            ("sk-" + "ant-[A-Za-z0-9_-]{20,}")
            ("AIza" + "Sy[A-Za-z0-9_-]{20,}")
          ];
        in
        {
          strictdoc = pkgs.runCommand "jcc-check-strictdoc" {
            nativeBuildInputs = [ pkgs.strictdoc ];
          } ''
            export HOME="$TMPDIR"
            export XDG_CACHE_HOME="$TMPDIR/.cache"
            mkdir -p "$XDG_CACHE_HOME"
            cp -r ${self} src
            chmod -R u+w src
            cd src
            strictdoc export --formats=html --output-dir="$out" .
          '';

          scripts = pkgs.runCommand "jcc-check-scripts" {
            nativeBuildInputs = with pkgs; [ bash coreutils jq git gnugrep gnused shellcheck ];
          } ''
            set -euo pipefail
            shellcheck ${self}/scripts/*.sh

            export TMP="$TMPDIR/work"
            mkdir -p "$TMP"

            # --- Test merge-json.sh ---
            echo '{"keep": true, "nested": {"a": 1, "b": 2}}' > "$TMP/target.json"
            echo '{"nested": {"b": 99, "c": 3}, "added": "yes"}' > "$TMP/overlay.json"
            bash ${self}/scripts/merge-json.sh "$TMP/target.json" "$TMP/overlay.json" 0600
            test "$(jq -r '.keep' "$TMP/target.json")" = "true"
            test "$(jq -r '.nested.a' "$TMP/target.json")" = "1"
            test "$(jq -r '.nested.b' "$TMP/target.json")" = "99"
            test "$(jq -r '.nested.c' "$TMP/target.json")" = "3"
            test "$(jq -r '.added' "$TMP/target.json")" = "yes"

            # Idempotency
            cp "$TMP/target.json" "$TMP/before.json"
            bash ${self}/scripts/merge-json.sh "$TMP/target.json" "$TMP/overlay.json" 0600
            diff -u "$TMP/before.json" "$TMP/target.json"

            # Symlink replacement
            ln -sfn "$TMP/target.json" "$TMP/sym.json"
            bash ${self}/scripts/merge-json.sh "$TMP/sym.json" "$TMP/overlay.json" 0644
            test ! -L "$TMP/sym.json"
            test -f "$TMP/sym.json"

            # Corrupted JSON backup
            echo '{not valid json' > "$TMP/bad.json"
            bash ${self}/scripts/merge-json.sh "$TMP/bad.json" "$TMP/overlay.json" 0644
            test "$(jq -r '.added' "$TMP/bad.json")" = "yes"
            ls "$TMP"/bad.json.bak.* >/dev/null

            # Manifest-tracked pruning (REQ-ARCH-006)
            echo '{"manual": {"keep": 1}, "mcpServers": {"userSrv": {"command": "usr"}}}' > "$TMP/prune.json"
            echo '{"mcpServers": {"a": {"command": "cmd-a"}, "b": {"command": "cmd-b"}}}' > "$TMP/prune-ov1.json"
            bash ${self}/scripts/merge-json.sh --manifest "$TMP/state/prune.manifest" "$TMP/prune.json" "$TMP/prune-ov1.json" 0644
            test "$(jq -r '.mcpServers.a.command' "$TMP/prune.json")" = "cmd-a"
            test "$(jq -r '.mcpServers.b.command' "$TMP/prune.json")" = "cmd-b"
            test "$(jq -r '.mcpServers.userSrv.command' "$TMP/prune.json")" = "usr"
            # Remove server b; keep a and userSrv
            echo '{"mcpServers": {"a": {"command": "cmd-a"}}}' > "$TMP/prune-ov2.json"
            bash ${self}/scripts/merge-json.sh --manifest "$TMP/state/prune.manifest" "$TMP/prune.json" "$TMP/prune-ov2.json" 0644
            test "$(jq -r '.mcpServers.a.command' "$TMP/prune.json")" = "cmd-a"
            test "$(jq -r '.mcpServers | has("b")' "$TMP/prune.json")" = "false"
            test "$(jq -r '.mcpServers.userSrv.command' "$TMP/prune.json")" = "usr"
            # Empty overlay removes server a while preserving manual and userSrv
            echo '{}' > "$TMP/prune-empty.json"
            bash ${self}/scripts/merge-json.sh --manifest "$TMP/state/prune.manifest" "$TMP/prune.json" "$TMP/prune-empty.json" 0644
            test "$(jq -r '.mcpServers | has("a")' "$TMP/prune.json")" = "false"
            test "$(jq -r '.mcpServers.userSrv.command' "$TMP/prune.json")" = "usr"
            test "$(jq -r '.manual.keep' "$TMP/prune.json")" = "1"
            # Empty parent object pruned when no sibling remains
            echo '{}' > "$TMP/prune-parent.json"
            echo '{"only": {"nested": {"x": 1}}}' > "$TMP/prune-parent-ov.json"
            bash ${self}/scripts/merge-json.sh --manifest "$TMP/state/parent.manifest" "$TMP/prune-parent.json" "$TMP/prune-parent-ov.json" 0644
            bash ${self}/scripts/merge-json.sh --manifest "$TMP/state/parent.manifest" "$TMP/prune-parent.json" "$TMP/prune-empty.json" 0644
            test "$(jq -r 'has("only")' "$TMP/prune-parent.json")" = "false"

            # Runtime secret resolution (REQ-EXT-007)
            cat >"$TMP/test.env" <<'ENVEOF'
# comment line
export FOO="super-secret-foo"
BAR='super-secret-bar'
ENVEOF
            echo '{"X-Json": "super-secret-json"}' > "$TMP/headers.json"
            printf 'super-secret-tok\n' > "$TMP/tok.secret"
            cat >"$TMP/secrets-spec.json" <<SPECEOF
{
  "entries": [
    {
      "targetPath": ["mcpServers", "local", "env"],
      "envFiles": ["$TMP/test.env"],
      "jsonFiles": [],
      "secretMap": [
        { "key": "API_KEY", "file": "$TMP/tok.secret", "prefix": "" }
      ]
    },
    {
      "targetPath": ["mcpServers", "remote", "headers"],
      "envFiles": [],
      "jsonFiles": ["$TMP/headers.json"],
      "secretMap": [
        { "key": "Authorization", "file": "$TMP/tok.secret", "prefix": "Bearer " }
      ]
    }
  ]
}
SPECEOF
            echo '{"mcpServers": {"local": {"command": "echo"}, "remote": {"url": "https://example.invalid/mcp"}}}' > "$TMP/sec-ov.json"
            bash ${self}/scripts/merge-json.sh --manifest "$TMP/state/sec.manifest" --secrets-spec "$TMP/secrets-spec.json" "$TMP/sec-out.json" "$TMP/sec-ov.json" 0644
            test "$(jq -r '.mcpServers.local.env.FOO' "$TMP/sec-out.json")" = "super-secret-foo"
            test "$(jq -r '.mcpServers.local.env.BAR' "$TMP/sec-out.json")" = "super-secret-bar"
            test "$(jq -r '.mcpServers.local.env.API_KEY' "$TMP/sec-out.json")" = "super-secret-tok"
            test "$(jq -r '.mcpServers.remote.headers["X-Json"]' "$TMP/sec-out.json")" = "super-secret-json"
            test "$(jq -r '.mcpServers.remote.headers.Authorization' "$TMP/sec-out.json")" = "Bearer super-secret-tok"
            # Target file forced to 0600 when secrets resolved
            test "$(stat -c '%a' "$TMP/sec-out.json")" = "600"
            # Manifest stores only key paths, never secret values
            if grep -q 'super-secret' "$TMP/state/sec.manifest"; then
              echo "ERROR: secret value leaked into manifest" >&2
              exit 1
            fi
            # Removing secrets spec prunes secret keys on next run
            bash ${self}/scripts/merge-json.sh --manifest "$TMP/state/sec.manifest" "$TMP/sec-out.json" "$TMP/sec-ov.json" 0644
            test "$(jq -r '.mcpServers.local | has("env")' "$TMP/sec-out.json")" = "false"
            test "$(jq -r '.mcpServers.remote | has("headers")' "$TMP/sec-out.json")" = "false"

            # --- Test agents-link-claude.sh ---
            mkdir -p "$TMP/repo"
            git -C "$TMP/repo" init -q
            echo "# Rules" > "$TMP/repo/AGENTS.md"
            bash ${self}/scripts/agents-link-claude.sh --link "$TMP/repo"
            test -L "$TMP/repo/CLAUDE.md"
            test "$(readlink "$TMP/repo/CLAUDE.md")" = "AGENTS.md"
            # Idempotent
            bash ${self}/scripts/agents-link-claude.sh --link "$TMP/repo"
            # Install git hooks
            bash ${self}/scripts/agents-link-claude.sh --install-hook "$TMP/repo"
            test -x "$TMP/repo/.git/hooks/post-checkout"
            test -x "$TMP/repo/.git/hooks/post-merge"
            # Refuse to overwrite regular file
            rm "$TMP/repo/CLAUDE.md"
            echo "manual copy" > "$TMP/repo/CLAUDE.md"
            if bash ${self}/scripts/agents-link-claude.sh --link "$TMP/repo" 2>/dev/null; then
              echo "ERROR: expected refusal to overwrite non-symlink CLAUDE.md" >&2
              exit 1
            fi
            # --if-exists silently succeeds when AGENTS.md missing
            mkdir -p "$TMP/empty"
            bash ${self}/scripts/agents-link-claude.sh --if-exists "$TMP/empty"

            # --- Test agent-tab.sh ---
            export JCC_TAB_OUT="$TMP/tab.out"
            export JCC_TAB_STATE_FILE="$TMP/tab.state"
            unset TMUX || true

            bash ${self}/scripts/agent-tab.sh init "auth refactor"
            expected_init=$'\033]0;🛑 auth refactor\007'
            test "$(cat "$JCC_TAB_OUT")" = "$expected_init"

            # Hook working (claude/antigravity): stdout MUST be exact {}
            hook_out="$(printf '{"foo":"bar"}' | bash ${self}/scripts/agent-tab.sh hook antigravity working)"
            test "$hook_out" = "{}"
            expected_work=$'\033]0;⏳ auth refactor\007'
            test "$(cat "$JCC_TAB_OUT")" = "$expected_work"

            # Rename preserves current working symbol
            bash ${self}/scripts/agent-tab.sh rename "flake setup"
            expected_ren=$'\033]0;⏳ flake setup\007'
            test "$(cat "$JCC_TAB_OUT")" = "$expected_ren"

            # tmux DCS passthrough
            export TMUX="/tmp/tmux-1000/default,123,0"
            hook_out2="$(printf '{}' | bash ${self}/scripts/agent-tab.sh hook claude waiting)"
            test "$hook_out2" = "{}"
            expected_tmux=$'\033Ptmux;\033\033]0;🛑 flake setup\007\033\\'
            test "$(cat "$JCC_TAB_OUT")" = "$expected_tmux"

            # Restore cleans state file
            bash ${self}/scripts/agent-tab.sh restore
            test ! -f "$JCC_TAB_STATE_FILE"

            # Fail-open with unwritable/missing target
            unset JCC_TAB_OUT
            unset TMUX || true
            export JCC_TAB_TTY="/nonexistent/tty"
            hook_out3="$(bash ${self}/scripts/agent-tab.sh hook antigravity working)"
            test "$hook_out3" = "{}"

            # Claude terminalSequence fallback when no TTY is writable outside tmux
            claude_seq="$(bash ${self}/scripts/agent-tab.sh hook claude working)"
            printf '%s\n' "$claude_seq" | jq -e '.terminalSequence | contains("⏳")' >/dev/null

            # --- Test Option B: set-topic, session-start reminders, and manual pinning ---
            export JCC_TAB_OUT="$TMP/tab2.out"
            export JCC_TAB_STATE_FILE="$TMP/tab2.state"
            unset JCC_TAB_TOPIC || true
            unset JCC_TAB_TTY || true
            rm -f "$JCC_TAB_STATE_FILE" "$JCC_TAB_OUT"

            bash ${self}/scripts/agent-tab.sh init
            agy_start="$(bash ${self}/scripts/agent-tab.sh hook antigravity session-start)"
            printf '%s\n' "$agy_start" | jq -e '.injectSteps[0].systemMessage.systemMessage | contains("agent-tab set-topic")' >/dev/null
            claude_start="$(bash ${self}/scripts/agent-tab.sh hook claude session-start)"
            printf '%s\n' "$claude_start" | jq -e '.hookSpecificOutput.additionalContext | contains("agent-tab set-topic")' >/dev/null

            bash ${self}/scripts/agent-tab.sh set-status working
            bash ${self}/scripts/agent-tab.sh set-topic "WSL tab hooks"
            expected_auto=$'\033]0;⏳ WSL tab hooks\007'
            test "$(cat "$JCC_TAB_OUT")" = "$expected_auto"
            test "$(bash ${self}/scripts/agent-tab.sh hook antigravity session-start)" = "{}"
            test "$(bash ${self}/scripts/agent-tab.sh hook claude session-start)" = "{}"

            bash ${self}/scripts/agent-tab.sh rename "manual pin"
            bash ${self}/scripts/agent-tab.sh set-topic "should not overwrite"
            expected_manual=$'\033]0;⏳ manual pin\007'
            test "$(cat "$JCC_TAB_OUT")" = "$expected_manual"
            test "$(bash ${self}/scripts/agent-tab.sh hook antigravity session-start)" = "{}"

            # --- Test agent-wrapper.sh ---
            cat >"$TMP/fake-bin" <<EOF
#!${pkgs.bash}/bin/bash
printf '%s\n' "\$*"
EOF
            chmod +x "$TMP/fake-bin"

            # agy injects --mode auto and --default-arg
            test "$(bash ${self}/scripts/agent-wrapper.sh antigravity "$TMP/fake-bin" --auto-mode 1 --tab-enable 0 --default-arg --sandbox --)" = "--mode auto --sandbox"
            # agy skips injection for subcommand, --help, and explicit mode override
            test "$(bash ${self}/scripts/agent-wrapper.sh antigravity "$TMP/fake-bin" --auto-mode 1 --tab-enable 0 -- login)" = "login"
            test "$(bash ${self}/scripts/agent-wrapper.sh antigravity "$TMP/fake-bin" --auto-mode 1 --tab-enable 0 -- --help)" = "--help"
            test "$(bash ${self}/scripts/agent-wrapper.sh antigravity "$TMP/fake-bin" --auto-mode 1 --tab-enable 0 -- --mode plan)" = "--mode plan"

            # claude injects --permission-mode auto, skips doctor and explicit overrides
            test "$(bash ${self}/scripts/agent-wrapper.sh claude "$TMP/fake-bin" --auto-mode 1 --tab-enable 0 --)" = "--permission-mode auto"
            test "$(bash ${self}/scripts/agent-wrapper.sh claude "$TMP/fake-bin" --auto-mode 1 --tab-enable 0 -- doctor)" = "doctor"
            test "$(bash ${self}/scripts/agent-wrapper.sh claude "$TMP/fake-bin" --auto-mode 1 --tab-enable 0 -- --permission-mode plan)" = "--permission-mode plan"
            test "$(bash ${self}/scripts/agent-wrapper.sh claude "$TMP/fake-bin" --auto-mode 1 --tab-enable 0 -- --dangerously-skip-permissions)" = "--dangerously-skip-permissions"

            # opencode injects --auto, skips mcp and explicit --auto
            test "$(bash ${self}/scripts/agent-wrapper.sh opencode "$TMP/fake-bin" --auto-mode 1 --tab-enable 0 --)" = "--auto"
            test "$(bash ${self}/scripts/agent-wrapper.sh opencode "$TMP/fake-bin" --auto-mode 1 --tab-enable 0 -- mcp list)" = "mcp list"
            test "$(bash ${self}/scripts/agent-wrapper.sh opencode "$TMP/fake-bin" --auto-mode 1 --tab-enable 0 -- --auto)" = "--auto"

            # Plain title and restore preserve pinned topic without status symbol (GAP 2.3)
            unset TMUX || true
            bash ${self}/scripts/agent-tab.sh plain "pinned topic"
            expected_plain=$'\033]0;pinned topic\007'
            test "$(cat "$JCC_TAB_OUT")" = "$expected_plain"
            export JCC_TAB_TOPIC="pinned topic"
            bash ${self}/scripts/agent-tab.sh restore
            test "$(cat "$JCC_TAB_OUT")" = "$expected_plain"
            unset JCC_TAB_TOPIC || true

            # Leading-flag subcommand detection (GAP 2.4)
            test "$(bash ${self}/scripts/agent-wrapper.sh claude "$TMP/fake-bin" --auto-mode 1 --tab-enable 0 -- --debug doctor)" = "--debug doctor"
            test "$(bash ${self}/scripts/agent-wrapper.sh antigravity "$TMP/fake-bin" --auto-mode 1 --tab-enable 0 -- --log-file /tmp/agy.log login)" = "--log-file /tmp/agy.log login"
            test "$(bash ${self}/scripts/agent-wrapper.sh opencode "$TMP/fake-bin" --auto-mode 1 --tab-enable 0 -- --log-level debug mcp list)" = "--log-level debug mcp list"
            test "$(bash ${self}/scripts/agent-wrapper.sh claude "$TMP/fake-bin" --auto-mode 1 --tab-enable 0 -- --model sonnet "fix bug")" = "--permission-mode auto --model sonnet fix bug"

            # auto-mode 0 disables injection
            test "$(bash ${self}/scripts/agent-wrapper.sh claude "$TMP/fake-bin" --auto-mode 0 --tab-enable 0 -- --model sonnet)" = "--model sonnet"

            touch "$out"
          '';

          skills = pkgs.runCommand "jcc-check-skills" {
            nativeBuildInputs = with pkgs; [ coreutils gnugrep findutils ];
          } ''
            set -euo pipefail
            count=0
            while IFS= read -r skill_file; do
              count=$((count + 1))
              head -n 1 "$skill_file" | grep -qx -- '---' || {
                echo "Missing YAML frontmatter start in $skill_file" >&2
                exit 1
              }
              grep -qE '^name:[[:space:]]*[^[:space:]]+' "$skill_file" || {
                echo "Missing name field in $skill_file" >&2
                exit 1
              }
              grep -qE '^description:[[:space:]]*[^[:space:]]+' "$skill_file" || {
                echo "Missing description field in $skill_file" >&2
                exit 1
              }
            done < <(find ${self}/skills -name SKILL.md -type f)
            test "$count" -gt 0 || {
              echo "No SKILL.md files found under skills/" >&2
              exit 1
            }
            echo "Validated $count skill(s)" > "$out"
          '';

          hm-eval-all-enabled =
            assert assertTrue allEnabledOk "hm-eval-all-enabled failed";
            pkgs.runCommand "jcc-check-hm-eval-all-enabled" {
              nativeBuildInputs = [ pkgs.jq pkgs.gnugrep ];
            } ''
              # Verify Antigravity MCP overlay projects remote headers (GAP 1.1).
              agy_cmd=${lib.escapeShellArg allEnabledCfg.home.activation.jccAntigravityMcp.data}
              agy_overlay="$(printf '%s\n' "$agy_cmd" | grep -oE '/nix/store/[^" ]+-jcc-antigravity-mcp\.json' | head -n 1)"
              test -n "$agy_overlay"
              jq -e '.mcpServers.remote.headers["X-Custom"] == "val"' "$agy_overlay" >/dev/null
              echo "ok" > "$out"
            '';

          hm-eval-selective =
            assert assertTrue selectiveOk "hm-eval-selective failed";
            pkgs.runCommand "jcc-check-hm-eval-selective" { } ''
              echo "ok" > "$out"
            '';

          hm-eval-zsh =
            assert assertTrue zshOk "hm-eval-zsh failed";
            pkgs.runCommand "jcc-check-hm-eval-zsh" {
              nativeBuildInputs = with pkgs; [ zsh bash ];
            } ''
              set -euo pipefail
              cat >"$TMPDIR/init.zsh" <<'ZSHEOF'
${zshCfg.programs.zsh.initContent}
ZSHEOF
              zsh -n "$TMPDIR/init.zsh"
              cat >"$TMPDIR/init.bash" <<'BASHEOF'
${allEnabledCfg.programs.bash.initExtra}
BASHEOF
              bash -n "$TMPDIR/init.bash"
              echo "ok" > "$out"
            '';

          opencode-plugin = pkgs.runCommand "jcc-check-opencode-plugin" {
            nativeBuildInputs = with pkgs; [ nodejs bash coreutils gnused ];
          } ''
            set -euo pipefail
            export TMP="$TMPDIR/opencode-test"
            mkdir -p "$TMP"
            touch "$TMP/calls.log"

            cat >"$TMP/fake-agent-tab" <<EOF
#!${pkgs.bash}/bin/bash
printf '%s\n' "\$*" >> "$TMP/calls.log"
EOF
            chmod +x "$TMP/fake-agent-tab"

            sed "s|@AGENT_TAB_BIN@|$TMP/fake-agent-tab|g" ${self}/plugins/opencode-tab-title.js > "$TMP/plugin.mjs"
            node --check "$TMP/plugin.mjs"

            cat >"$TMP/test.mjs" <<'TESTEOF'
import assert from "node:assert/strict";
import fs from "node:fs";
import plugin from "./plugin.mjs";

assert.equal(plugin.id, "jcc-tab-title");
assert.equal(typeof plugin.setup, "function");

// Fail open when ctx.data is missing.
assert.equal(plugin.setup({}), undefined);

const handlers = new Map();
let unsubCount = 0;
const mockCtx = {
  data: {
    on(eventName, handler) {
      handlers.set(eventName, handler);
      return () => {
        unsubCount += 1;
        handlers.delete(eventName);
      };
    },
  },
};

const cleanup = plugin.setup(mockCtx);
assert.equal(typeof cleanup, "function");

handlers.get("session.status")({ status: { type: "busy" } });
handlers.get("session.status")({ status: { type: "idle" } });
handlers.get("session.idle")({});
handlers.get("permission.asked")({});
handlers.get("permission.updated")({});
handlers.get("session.updated")({ info: { title: "New session - 123" } });
handlers.get("session.updated")({ info: { title: "Untitled" } });
handlers.get("session.updated")({ info: { title: "MCP secrets fix" } });

const logFile = process.env.TMP + "/calls.log";
const expected = [
  "set-status working",
  "set-status waiting",
  "set-status waiting",
  "set-status waiting",
  "set-status waiting",
  "set-topic MCP secrets fix",
];

const deadline = Date.now() + 2000;
let lines = [];
while (Date.now() < deadline) {
  lines = fs.readFileSync(logFile, "utf8").split("\n").filter(Boolean);
  if (lines.length >= expected.length) break;
  await new Promise((r) => setTimeout(r, 25));
}

assert.deepEqual(lines.sort(), [...expected].sort());
const beforeCleanup = handlers.size;
assert.ok(beforeCleanup > 0);
cleanup();
assert.equal(unsubCount, beforeCleanup);
assert.equal(handlers.size, 0);
TESTEOF

            cd "$TMP"
            node "$TMP/test.mjs"
            echo "ok" > "$out"
          '';

          hygiene = pkgs.runCommand "jcc-check-hygiene" {
            nativeBuildInputs = with pkgs; [ coreutils gnugrep findutils ];
          } ''
            set -euo pipefail
            test -L "${self}/CLAUDE.md" || {
              echo "ERROR: CLAUDE.md must be a symlink" >&2
              exit 1
            }
            test "$(readlink "${self}/CLAUDE.md")" = "AGENTS.md" || {
              echo "ERROR: CLAUDE.md must be a relative symlink to AGENTS.md" >&2
              exit 1
            }
            pattern=${lib.escapeShellArg secretPattern}
            rc=0
            grep -rnE --exclude=flake.lock -e "$pattern" ${self} || rc=$?
            if [ "$rc" -eq 0 ]; then
              echo "ERROR: potential secret pattern detected" >&2
              exit 1
            elif [ "$rc" -ne 1 ]; then
              echo "ERROR: hygiene grep failed with exit code $rc" >&2
              exit "$rc"
            fi
            echo "ok" > "$out"
          '';
        }
      );
    };
}
