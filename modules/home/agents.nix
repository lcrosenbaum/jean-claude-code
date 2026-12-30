# @relation(REQ-ARCH-001, scope=file)
# @relation(REQ-ARCH-002, scope=file)
# @relation(REQ-ARCH-003, scope=file)
# @relation(REQ-ARCH-004, scope=file)
# @relation(REQ-ARCH-005, scope=file)
{ agent-skills-nix, flakeRoot }:
{ config, lib, pkgs, ... }:
let
  cfg = config.programs.agents;

  secretRefType = lib.types.oneOf [
    lib.types.str
    (lib.types.submodule {
      options = {
        file = lib.mkOption {
          type = lib.types.str;
          description = "Runtime path to a file holding the secret value (e.g., sops-nix secret path). Never stored in /nix/store.";
        };

        prefix = lib.mkOption {
          type = lib.types.str;
          default = "";
          description = "Optional literal prefix prepended to the secret value (e.g., \"Bearer \").";
        };
      };
    })
  ];

  normalizeSecretMap = mapVal:
    lib.mapAttrsToList (key: ref:
      if builtins.isString ref then
        { inherit key; file = ref; prefix = ""; }
      else
        { inherit key; file = ref.file; prefix = ref.prefix; }
    ) mapVal;

  mkMcpSecretsSpec = { rootKey, envKey, servers }:
    let
      stdioEntries = lib.filter (e: e.envFiles != [ ] || e.secretMap != [ ]) (
        lib.mapAttrsToList (name: srv: {
          targetPath = [ rootKey name envKey ];
          envFiles = srv.envFiles;
          jsonFiles = [ ];
          secretMap = normalizeSecretMap srv.secretEnv;
        }) (lib.filterAttrs (_: srv: srv.enabled && srv.command != null) servers)
      );
      httpEntries = lib.filter (e: e.jsonFiles != [ ] || e.secretMap != [ ]) (
        lib.mapAttrsToList (name: srv: {
          targetPath = [ rootKey name "headers" ];
          envFiles = [ ];
          jsonFiles = lib.optional (srv.headersFile != null) srv.headersFile;
          secretMap = normalizeSecretMap srv.secretHeaders;
        }) (lib.filterAttrs (_: srv: srv.enabled && srv.url != null) servers)
      );
    in
    {
      entries = stdioEntries ++ httpEntries;
    };

  mcpServerModule = lib.types.submodule {
    options = {
      enabled = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether this MCP server is enabled across active agents.";
      };

      command = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Executable command for local stdio MCP servers.";
      };

      args = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Arguments passed to the stdio MCP command.";
      };

      env = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        default = { };
        description = "Non-secret environment variables for local stdio MCP servers (stored in /nix/store).";
      };

      envFiles = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Runtime .env file paths parsed into env/environment at activation time (never stored in /nix/store).";
      };

      secretEnv = lib.mkOption {
        type = lib.types.attrsOf secretRefType;
        default = { };
        description = "Map of env variable names to runtime secret file paths (or { file, prefix }), e.g., config.sops.secrets.<name>.path.";
      };

      url = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Streamable HTTP endpoint URL for remote MCP servers.";
      };

      headers = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        default = { };
        description = "Non-secret HTTP headers for remote MCP servers (stored in /nix/store).";
      };

      headersFile = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Runtime JSON object file path merged into headers at activation time (e.g., sops template path).";
      };

      secretHeaders = lib.mkOption {
        type = lib.types.attrsOf secretRefType;
        default = { };
        description = "Map of HTTP header names to runtime secret file paths (or { file, prefix }), e.g., { file = config.sops.secrets.tok.path; prefix = \"Bearer \"; }.";
      };
    };
  };

  commandModule = lib.types.submodule {
    options = {
      description = lib.mkOption {
        type = lib.types.str;
        default = "";
        description = "Short description shown in command/skill discovery.";
      };

      prompt = lib.mkOption {
        type = lib.types.str;
        description = "Markdown prompt template executed when the command is invoked.";
      };
    };
  };

  mergeJsonScript = pkgs.writeShellApplication {
    name = "jcc-merge-json";
    runtimeInputs = with pkgs; [ jq coreutils ];
    text = builtins.readFile (flakeRoot + "/scripts/merge-json.sh");
  };

  agentTabPackage = pkgs.writeShellApplication {
    name = "agent-tab";
    runtimeInputs = with pkgs; [ coreutils gnused git ];
    text = builtins.readFile (flakeRoot + "/scripts/agent-tab.sh");
  };

  agentWrapperPackage = pkgs.writeShellApplication {
    name = "jcc-agent-wrap";
    runtimeInputs = with pkgs; [ coreutils agentTabPackage ];
    text = builtins.readFile (flakeRoot + "/scripts/agent-wrapper.sh");
  };

  wrapAgentPackage = { agentName, binName, package, autoMode, defaultArgs }:
    let
      extraFlags = lib.concatMap (arg: [ "--default-arg" arg ]) defaultArgs;
      wrapperArgs = [
        agentName
        "${package}/bin/${binName}"
        "--auto-mode"
        (if autoMode then "1" else "0")
        "--tab-enable"
        (if cfg.terminal.enable then "1" else "0")
      ] ++ extraFlags;
    in
    pkgs.symlinkJoin {
      name = "${binName}-jcc-wrapped";
      paths = [ package ];
      postBuild = ''
        mkdir -p "$out/bin"
        rm -f "$out/bin/${binName}"
        cat >"$out/bin/${binName}" <<'EOF'
        #!/usr/bin/env bash
        exec ${lib.getExe agentWrapperPackage} ${lib.escapeShellArgs wrapperArgs} -- "$@"
        EOF
        chmod +x "$out/bin/${binName}"
      '';
    };

  renderMarkdownCommand = name: cmd:
    let
      frontmatterLines =
        (lib.optional (cmd.description != "") "description: ${builtins.toJSON cmd.description}");
      frontmatter =
        if frontmatterLines == [ ] then
          ""
        else
          "---\n${lib.concatStringsSep "\n" frontmatterLines}\n---\n\n";
    in
    frontmatter + cmd.prompt;

  renderAntigravitySkill = name: cmd:
    let
      desc = if cmd.description != "" then cmd.description else "Shared custom command: ${name}";
    in
    ''
      ---
      name: ${builtins.toJSON name}
      description: ${builtins.toJSON desc}
      ---

      ${cmd.prompt}'';
in
{
  imports = [
    agent-skills-nix.homeManagerModules.default
    ./instructions.nix
    ./skills.nix
    ./claude.nix
    ./antigravity.nix
    ./opencode.nix
    ./terminal.nix
  ];

  options.programs.agents = {
    enable = lib.mkEnableOption "unified configuration for Claude Code, Antigravity, and OpenCode2";

    autoMode = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Enable auto mode by default in wrapped agent CLIs (agy, claude, opencode).";
    };

    claude = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Enable Claude Code installation and configuration.";
      };

      package = lib.mkOption {
        type = lib.types.nullOr lib.types.package;
        default = pkgs.claude-code;
        defaultText = lib.literalExpression "pkgs.claude-code";
        description = "Claude Code package to install, or null if managed externally.";
      };

      autoMode = lib.mkOption {
        type = lib.types.bool;
        default = cfg.autoMode;
        defaultText = lib.literalExpression "config.programs.agents.autoMode";
        description = "Pass --permission-mode auto to interactive claude sessions by default.";
      };

      defaultArgs = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Additional default CLI arguments injected for interactive claude sessions.";
      };

      extraSettings = lib.mkOption {
        type = lib.types.attrsOf lib.types.anything;
        default = { };
        description = "Extra settings deep-merged into ~/.claude/settings.json.";
      };
    };

    antigravity = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Enable Antigravity installation and configuration.";
      };

      package = lib.mkOption {
        type = lib.types.nullOr lib.types.package;
        default = pkgs.antigravity-cli;
        defaultText = lib.literalExpression "pkgs.antigravity-cli";
        description = "Antigravity CLI package to install, or null if managed externally.";
      };

      autoMode = lib.mkOption {
        type = lib.types.bool;
        default = cfg.autoMode;
        defaultText = lib.literalExpression "config.programs.agents.autoMode";
        description = "Pass --mode auto to interactive agy sessions by default.";
      };

      defaultArgs = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Additional default CLI arguments injected for interactive agy sessions.";
      };

      extraHooks = lib.mkOption {
        type = lib.types.attrsOf lib.types.anything;
        default = { };
        description = "Extra named hook entries deep-merged into ~/.gemini/config/hooks.json.";
      };
    };

    opencode = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Enable OpenCode2 installation and configuration.";
      };

      package = lib.mkOption {
        type = lib.types.nullOr lib.types.package;
        default = pkgs.opencode;
        defaultText = lib.literalExpression "pkgs.opencode";
        description = "OpenCode package to install, or null if managed externally.";
      };

      autoMode = lib.mkOption {
        type = lib.types.bool;
        default = cfg.autoMode;
        defaultText = lib.literalExpression "config.programs.agents.autoMode";
        description = "Pass --auto to interactive opencode sessions by default.";
      };

      defaultArgs = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Additional default CLI arguments injected for interactive opencode sessions.";
      };

      extraSettings = lib.mkOption {
        type = lib.types.attrsOf lib.types.anything;
        default = { };
        description = "Extra settings deep-merged into ~/.config/opencode/opencode.json.";
      };
    };

    instructions = {
      text = lib.mkOption {
        type = lib.types.str;
        default = builtins.readFile (flakeRoot + "/templates/AGENTS.md");
        defaultText = lib.literalExpression "builtins.readFile ./templates/AGENTS.md";
        description = "Canonical global AGENTS.md content shared via symlinks across all enabled agents.";
      };

      extraText = lib.mkOption {
        type = lib.types.str;
        default = "";
        description = "Additional consumer-specific instructions appended to the canonical AGENTS.md.";
      };

      repoLinker = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Install the agents-link-claude helper for keeping repo CLAUDE.md symlinked to AGENTS.md.";
        };

        enableGitHook = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Configure a global git init.templateDir with post-checkout/post-merge hooks running agents-link-claude --if-exists.";
        };
      };
    };

    skills = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Automatically activate agent-skills-nix for enabled agents.";
      };

      enableAllBundled = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Enable all skills bundled under jean-claude-code/skills/.";
      };

      extraSources = lib.mkOption {
        type = lib.types.attrsOf lib.types.anything;
        default = { };
        description = "Additional sources merged into programs.agent-skills.sources.";
      };

      extraEnable = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Additional skill names appended to programs.agent-skills.skills.enable.";
      };

      antigravityDest = lib.mkOption {
        type = lib.types.str;
        default = "$HOME/.gemini/config/skills";
        description = "Destination path for Antigravity skills synced by agent-skills-nix.";
      };
    };

    mcpServers = lib.mkOption {
      type = lib.types.attrsOf mcpServerModule;
      default = { };
      description = "Shared MCP server definitions projected into every enabled agent's native config.";
    };

    commands = lib.mkOption {
      type = lib.types.attrsOf commandModule;
      default = {
        handoff = {
          description = "Create or resume an explicit cross-agent handoff note (local or global).";
          prompt = builtins.readFile (flakeRoot + "/commands/handoff.md");
        };
      };
      description = "Shared custom slash commands deployed to every enabled agent.";
    };

    terminal = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Enable terminal tab topic management and live working/waiting status hooks.";
      };

      workingSymbol = lib.mkOption {
        type = lib.types.str;
        default = "⏳";
        description = "Prefix symbol displayed while an agent is actively working.";
      };

      waitingSymbol = lib.mkOption {
        type = lib.types.str;
        default = "🛑";
        description = "Prefix symbol displayed while an agent waits for any user input.";
      };

      shellIntegration = {
        enableBash = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Add agent-topic and prompt-title integration to bash when programs.bash is enabled.";
        };

        enableZsh = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Add agent-topic and prompt-title integration to zsh when programs.zsh is enabled.";
        };
      };

      configureTmux = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Enable allow-passthrough on in programs.tmux when tmux is managed by Home Manager.";
      };
    };

    _internal = {
      flakeRoot = lib.mkOption {
        type = lib.types.path;
        default = flakeRoot;
        readOnly = true;
        internal = true;
      };

      mergeJsonScript = lib.mkOption {
        type = lib.types.package;
        default = mergeJsonScript;
        readOnly = true;
        internal = true;
      };

      agentTabPackage = lib.mkOption {
        type = lib.types.package;
        default = agentTabPackage;
        readOnly = true;
        internal = true;
      };

      agentWrapperPackage = lib.mkOption {
        type = lib.types.package;
        default = agentWrapperPackage;
        readOnly = true;
        internal = true;
      };

      wrapAgentPackage = lib.mkOption {
        type = lib.types.anything;
        default = wrapAgentPackage;
        readOnly = true;
        internal = true;
      };

      renderMarkdownCommand = lib.mkOption {
        type = lib.types.anything;
        default = renderMarkdownCommand;
        readOnly = true;
        internal = true;
      };

      renderAntigravitySkill = lib.mkOption {
        type = lib.types.anything;
        default = renderAntigravitySkill;
        readOnly = true;
        internal = true;
      };

      mkMcpSecretsSpec = lib.mkOption {
        type = lib.types.anything;
        default = mkMcpSecretsSpec;
        readOnly = true;
        internal = true;
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = lib.flatten (lib.mapAttrsToList (name: srv: [
      {
        assertion = (!srv.enabled) || ((srv.command != null) != (srv.url != null));
        message = "programs.agents.mcpServers.${name}: specify exactly one of `command` (stdio) or `url` (Streamable HTTP).";
      }
      {
        assertion = (!srv.enabled) || (srv.url == null) || (srv.envFiles == [ ] && srv.secretEnv == { });
        message = "programs.agents.mcpServers.${name}: `envFiles` and `secretEnv` apply only to stdio (`command`) servers.";
      }
      {
        assertion = (!srv.enabled) || (srv.command == null) || (srv.headersFile == null && srv.secretHeaders == { });
        message = "programs.agents.mcpServers.${name}: `headersFile` and `secretHeaders` apply only to remote HTTP (`url`) servers.";
      }
    ]) cfg.mcpServers);
  };
}
