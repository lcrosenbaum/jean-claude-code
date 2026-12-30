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

  enabledMcp = lib.filterAttrs (_: srv: srv.enabled) cfg.mcpServers;
  opencodeMcp = lib.mapAttrs (_: srv:
    if srv.command != null then
      {
        type = "local";
        command = [ srv.command ] ++ srv.args;
        enabled = true;
      } // lib.optionalAttrs (srv.env != { }) { environment = srv.env; }
    else
      {
        type = "remote";
        url = srv.url;
        enabled = true;
      } // lib.optionalAttrs (srv.headers != { }) { headers = srv.headers; }
  ) enabledMcp;

  baseSettings = lib.optionalAttrs (opencodeMcp != { }) {
    mcp = opencodeMcp;
  };

  settingsOverlay = lib.recursiveUpdate baseSettings cfg.opencode.extraSettings;
  settingsOverlayFile = pkgs.writeText "jcc-opencode-settings.json" (builtins.toJSON settingsOverlay);

  mcpSecretsSpec = cfg._internal.mkMcpSecretsSpec {
    rootKey = "mcp";
    envKey = "environment";
    servers = cfg.mcpServers;
  };
  mcpSecretsSpecArg = lib.optionalString (mcpSecretsSpec.entries != [ ])
    '' --secrets-spec "${pkgs.writeText "jcc-opencode-mcp-secrets.json" (builtins.toJSON mcpSecretsSpec)}"'';

  manifestDir = "${config.home.homeDirectory}/.local/state/jean-claude-code/managed";

  pluginSource = builtins.replaceStrings
    [ "@AGENT_TAB_BIN@" ]
    [ agentTabBin ]
    (builtins.readFile (cfg._internal.flakeRoot + "/plugins/opencode-tab-title.js"));

  commandFiles = lib.mapAttrs' (name: cmd: {
    name = ".config/opencode/commands/${name}.md";
    value = {
      text = cfg._internal.renderMarkdownCommand name cmd;
    };
  }) cfg.commands;
in
{
  config = lib.mkIf (cfg.enable && cfg.opencode.enable) {
    home.packages = lib.optional (cfg.opencode.package != null) (
      cfg._internal.wrapAgentPackage {
        agentName = "opencode";
        binName = "opencode";
        package = cfg.opencode.package;
        inherit (cfg.opencode) autoMode defaultArgs;
      }
    );

    home.file = commandFiles // lib.optionalAttrs cfg.terminal.enable {
      ".config/opencode/plugins/jcc-tab-title.js".text = pluginSource;
    };

    home.activation.jccOpencodeSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${mergeJsonBin} --manifest "${manifestDir}/opencode-settings.json"${mcpSecretsSpecArg} "${config.home.homeDirectory}/.config/opencode/opencode.json" "${settingsOverlayFile}" 0644
    '';
  };
}
