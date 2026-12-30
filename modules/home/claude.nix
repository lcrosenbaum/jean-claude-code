# @relation(REQ-ARCH-003, scope=file)
# @relation(REQ-ARCH-006, scope=file)
# @relation(REQ-EXT-007, scope=file)
# @relation(REQ-EXT-008, scope=file)
# @relation(REQ-TERM-003, scope=file)
{ config, lib, pkgs, ... }:
let
  cfg = config.programs.agents;
  agentTabBin = lib.getExe cfg._internal.agentTabPackage;
  mergeJsonBin = lib.getExe cfg._internal.mergeJsonScript;

  hookEntry = state: [
    {
      matcher = "";
      hooks = [
        {
          type = "command";
          command = "${agentTabBin} hook claude ${state}";
          timeout = 5;
        }
      ];
    }
  ];

  terminalSettings = lib.optionalAttrs cfg.terminal.enable {
    env = {
      CLAUDE_CODE_DISABLE_TERMINAL_TITLE = "1";
    };
    hooks = {
      SessionStart = hookEntry "session-start";
      UserPromptSubmit = hookEntry "working";
      PostToolUse = hookEntry "working";
      PermissionRequest = hookEntry "waiting";
      Stop = hookEntry "waiting";
    };
  };

  settingsOverlay = lib.recursiveUpdate terminalSettings cfg.claude.extraSettings;
  settingsOverlayFile = pkgs.writeText "jcc-claude-settings.json" (builtins.toJSON settingsOverlay);

  enabledMcp = lib.filterAttrs (_: srv: srv.enabled) cfg.mcpServers;
  claudeMcpServers = lib.mapAttrs (_: srv:
    if srv.command != null then
      {
        type = "stdio";
        command = srv.command;
        args = srv.args;
      } // lib.optionalAttrs (srv.env != { }) { inherit (srv) env; }
    else
      {
        type = "http";
        url = srv.url;
      } // lib.optionalAttrs (srv.headers != { }) { inherit (srv) headers; }
  ) enabledMcp;

  mcpOverlayFile = pkgs.writeText "jcc-claude-mcp.json" (builtins.toJSON (
    lib.optionalAttrs (claudeMcpServers != { }) {
      mcpServers = claudeMcpServers;
    }
  ));

  mcpSecretsSpec = cfg._internal.mkMcpSecretsSpec {
    rootKey = "mcpServers";
    envKey = "env";
    servers = cfg.mcpServers;
  };
  mcpSecretsSpecArg = lib.optionalString (mcpSecretsSpec.entries != [ ])
    '' --secrets-spec "${pkgs.writeText "jcc-claude-mcp-secrets.json" (builtins.toJSON mcpSecretsSpec)}"'';

  manifestDir = "${config.home.homeDirectory}/.local/state/jean-claude-code/managed";

  commandFiles = lib.mapAttrs' (name: cmd: {
    name = ".claude/commands/${name}.md";
    value = {
      text = cfg._internal.renderMarkdownCommand name cmd;
    };
  }) cfg.commands;
in
{
  config = lib.mkIf (cfg.enable && cfg.claude.enable) {
    home.packages = lib.optional (cfg.claude.package != null) (
      cfg._internal.wrapAgentPackage {
        agentName = "claude";
        binName = "claude";
        package = cfg.claude.package;
        inherit (cfg.claude) autoMode defaultArgs;
      }
    );

    home.file = commandFiles;

    home.activation.jccClaudeSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${mergeJsonBin} --manifest "${manifestDir}/claude-settings.json" "${config.home.homeDirectory}/.claude/settings.json" "${settingsOverlayFile}" 0644
    '';

    home.activation.jccClaudeMcp = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${mergeJsonBin} --manifest "${manifestDir}/claude-mcp.json"${mcpSecretsSpecArg} "${config.home.homeDirectory}/.claude.json" "${mcpOverlayFile}" 0600
    '';
  };
}
