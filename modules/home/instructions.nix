# @relation(REQ-EXT-001, scope=file)
# @relation(REQ-EXT-002, scope=file)
{ config, lib, pkgs, ... }:
let
  cfg = config.programs.agents;

  finalText =
    if cfg.instructions.extraText == "" then
      cfg.instructions.text
    else
      "${cfg.instructions.text}\n\n${cfg.instructions.extraText}";

  canonicalAgentsMd = pkgs.writeText "AGENTS.md" finalText;

  agentsLinkClaude = pkgs.writeShellApplication {
    name = "agents-link-claude";
    runtimeInputs = with pkgs; [ coreutils git gnugrep ];
    text = builtins.readFile (cfg._internal.flakeRoot + "/scripts/agents-link-claude.sh");
  };

  gitHookScript = pkgs.writeShellScript "jcc-link-claude-hook" ''
    # jean-claude-code: link CLAUDE.md -> AGENTS.md
    if [ -x "${lib.getExe agentsLinkClaude}" ]; then
      "${lib.getExe agentsLinkClaude}" --if-exists || true
    fi
  '';
in
{
  config = lib.mkIf cfg.enable {
    home.file = lib.mkMerge [
      {
        ".config/agents/AGENTS.md".source = canonicalAgentsMd;
      }
      (lib.mkIf cfg.claude.enable {
        ".claude/CLAUDE.md".source = canonicalAgentsMd;
      })
      (lib.mkIf cfg.antigravity.enable {
        ".gemini/config/AGENTS.md".source = canonicalAgentsMd;
      })
      (lib.mkIf cfg.opencode.enable {
        ".config/opencode/AGENTS.md".source = canonicalAgentsMd;
      })
      (lib.mkIf cfg.instructions.repoLinker.enableGitHook {
        ".config/agents/git-template/hooks/post-checkout" = {
          source = gitHookScript;
          executable = true;
        };
        ".config/agents/git-template/hooks/post-merge" = {
          source = gitHookScript;
          executable = true;
        };
      })
    ];

    home.packages = lib.mkIf cfg.instructions.repoLinker.enable [ agentsLinkClaude ];

    programs.git.settings.init.templateDir = lib.mkIf cfg.instructions.repoLinker.enableGitHook
      (lib.mkDefault "${config.home.homeDirectory}/.config/agents/git-template");
  };
}
