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

  terminalHooks = lib.optionalAttrs cfg.terminal.enable {
    jcc-tab-title = {
      SessionStart = [
        {
          type = "command";
          command = "${agentTabBin} hook antigravity session-start";
          timeout = 5;
        }
      ];
      PreInvocation = [
        {
          type = "command";
          command = "${agentTabBin} hook antigravity working";
          timeout = 5;
        }
      ];
      Stop = [
        {
          type = "command";
          command = "${agentTabBin} hook antigravity waiting";
          timeout = 5;
        }
      ];
    };
  };

  hooksOverlay = lib.recursiveUpdate terminalHooks cfg.antigravity.extraHooks;
  hooksOverlayFile = pkgs.writeText "jcc-antigravity-hooks.json" (builtins.toJSON hooksOverlay);

  enabledMcp = lib.filterAttrs (_: srv: srv.enabled) cfg.mcpServers;
  antigravityMcpServers = lib.mapAttrs (_: srv:
    if srv.command != null then
      {
        command = srv.command;
        args = srv.args;
      } // lib.optionalAttrs (srv.env != { }) { inherit (srv) env; }
    else
      {
        url = srv.url;
      }
  ) enabledMcp;

  mcpOverlayFile = pkgs.writeText "jcc-antigravity-mcp.json" (builtins.toJSON {
    mcpServers = antigravityMcpServers;
  });

  pluginCommandFiles = lib.mapAttrs' (name: cmd: {
    name = ".gemini/config/plugins/jcc-commands/skills/${name}/SKILL.md";
    value = {
      text = cfg._internal.renderAntigravitySkill name cmd;
    };
  }) cfg.commands;
in
{
  config = lib.mkIf (cfg.enable && cfg.antigravity.enable) {
    home.packages = lib.optional (cfg.antigravity.package != null) (
      cfg._internal.wrapAgentPackage {
        agentName = "antigravity";
        binName = "agy";
        package = cfg.antigravity.package;
        inherit (cfg.antigravity) autoMode defaultArgs;
      }
    );

    home.file = lib.mkIf (cfg.commands != { }) (
      {
        ".gemini/config/plugins/jcc-commands/plugin.json".text = builtins.toJSON {
          name = "jcc-commands";
        };
      } // pluginCommandFiles
    );

    home.activation.jccAntigravityHooks = lib.mkIf (hooksOverlay != { }) (
      lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        run ${mergeJsonBin} "${config.home.homeDirectory}/.gemini/config/hooks.json" "${hooksOverlayFile}" 0644
      ''
    );

    home.activation.jccAntigravityMcp = lib.mkIf (enabledMcp != { }) (
      lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        run ${mergeJsonBin} "${config.home.homeDirectory}/.gemini/config/mcp_config.json" "${mcpOverlayFile}" 0644
      ''
    );
  };
}
