# @relation(REQ-TERM-001, scope=file)
# @relation(REQ-TERM-002, scope=file)
# @relation(REQ-TERM-004, scope=file)
# @relation(REQ-TERM-006, scope=file)
{ config, lib, ... }:
let
  cfg = config.programs.agents;
  agentTabBin = lib.getExe cfg._internal.agentTabPackage;

  wrapperFor = name: lib.optionalString (name != "") ''
    ${name}() {
      _jcc_run_agent ${name} "$@"
    }
  '';

  shellSnippet = ''
    # jean-claude-code terminal tab topic and status helpers
    export JCC_TAB_WORKING_SYMBOL=${lib.escapeShellArg cfg.terminal.workingSymbol}
    export JCC_TAB_WAITING_SYMBOL=${lib.escapeShellArg cfg.terminal.waitingSymbol}

    agent-topic() {
      if [ "$#" -lt 1 ]; then
        echo "Usage: agent-topic <topic>" >&2
        return 1
      fi
      export JCC_TAB_TOPIC="$*"
      "${agentTabBin}" rename "$*"
    }

    _jcc_run_agent() {
      _jcc_tty="$(tty 2>/dev/null || true)"
      if [ "$_jcc_tty" = "not a tty" ]; then
        _jcc_tty=""
      fi
      (
        export JCC_TAB_TTY="$_jcc_tty"
        if [ -n "$_jcc_tty" ]; then
          _jcc_safe_tty="$(printf '%s' "$_jcc_tty" | tr '/:' '__' | tr -cd 'A-Za-z0-9_.-')"
          export JCC_TAB_STATE_FILE="''${XDG_RUNTIME_DIR:-''${TMPDIR:-/tmp}}/jcc-tab-$(id -u)/''${_jcc_safe_tty}.state"
        fi
        "${agentTabBin}" init
        trap '"${agentTabBin}" restore' EXIT INT TERM
        command "$@"
      )
    }

    ${lib.optionalString cfg.claude.enable (wrapperFor "claude")}
    ${lib.optionalString cfg.antigravity.enable (wrapperFor "agy")}
    ${lib.optionalString cfg.opencode.enable (wrapperFor "opencode")}
  '';
in
{
  config = lib.mkIf (cfg.enable && cfg.terminal.enable) {
    home.packages = [ cfg._internal.agentTabPackage ];

    programs.bash.initExtra = lib.mkIf (cfg.terminal.shellIntegration.enableBash && config.programs.bash.enable) shellSnippet;
    programs.zsh.initContent = lib.mkIf (cfg.terminal.shellIntegration.enableZsh && config.programs.zsh.enable) shellSnippet;
  };
}
