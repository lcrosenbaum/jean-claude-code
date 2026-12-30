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
                    home.homeDirectory = "/home/testuser";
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
              mcpServers.example = {
                command = "echo";
                args = [ "hello" ];
                env.EXAMPLE = "1";
              };
              mcpServers.remote = {
                url = "https://example.invalid/mcp";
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
            (assertTrue (allEnabledCfg.home.file ? ".gemini/config/plugins/jcc-commands/skills/handoff/SKILL.md")
              "antigravity handoff command plugin skill must be deployed")
            (assertTrue (allEnabledCfg.home.file ? ".config/opencode/commands/handoff.md")
              "opencode handoff command must be deployed")
            (assertTrue (allEnabledCfg.home.file ? ".config/opencode/plugins/jcc-tab-title.js")
              "opencode tab-title plugin must be deployed")
            (assertTrue (allEnabledCfg.home.activation ? jccClaudeSettings)
              "jccClaudeSettings activation script must be registered")
            (assertTrue (allEnabledCfg.home.activation ? jccClaudeMcp)
              "jccClaudeMcp activation script must be registered")
            (assertTrue (allEnabledCfg.home.activation ? jccAntigravityHooks)
              "jccAntigravityHooks activation script must be registered")
            (assertTrue (allEnabledCfg.home.activation ? jccAntigravityMcp)
              "jccAntigravityMcp activation script must be registered")
            (assertTrue (allEnabledCfg.home.activation ? jccOpencodeSettings)
              "jccOpencodeSettings activation script must be registered")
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
            pkgs.runCommand "jcc-check-hm-eval-all-enabled" { } ''
              echo "ok" > "$out"
            '';

          hm-eval-selective =
            assert assertTrue selectiveOk "hm-eval-selective failed";
            pkgs.runCommand "jcc-check-hm-eval-selective" { } ''
              echo "ok" > "$out"
            '';
        }
      );
    };
}
