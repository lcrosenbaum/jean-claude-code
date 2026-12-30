# @relation(REQ-TERM-001, scope=file)
# @relation(REQ-TERM-002, scope=file)
# @relation(REQ-TERM-004, scope=file)
# @relation(REQ-TERM-006, scope=file)
{ config, lib, ... }:
let
  cfg = config.programs.agents;
  agentTabBin = lib.getExe cfg._internal.agentTabPackage;
  agentWrapBin = lib.getExe cfg._internal.agentWrapperPackage;

  tabEnableFlag = if cfg.terminal.enable then "1" else "0";

  externalWrapperFor = { agentName, binName, autoMode, defaultArgs }:
    let
      extraFlags = lib.concatMap (arg: [ "--default-arg" arg ]) defaultArgs;
    in
    ''
      ${binName}() {
        _jcc_real="$(type -P ${binName} 2>/dev/null || command -v ${binName} 2>/dev/null)"
        if [ -z "$_jcc_real" ]; then
          echo "${binName}: command not found" >&2
          return 127
        fi
        "${agentWrapBin}" ${lib.escapeShellArg agentName} "$_jcc_real" --auto-mode ${if autoMode then "1" else "0"} --tab-enable ${tabEnableFlag} ${lib.escapeShellArgs extraFlags} -- "$@"
      }
    '';

  hasExternalWrappers =
    (cfg.claude.enable && cfg.claude.package == null)
    || (cfg.antigravity.enable && cfg.antigravity.package == null)
    || (cfg.opencode.enable && cfg.opencode.package == null);

  externalWrappersSnippet = ''
    # jean-claude-code wrappers for externally managed agent binaries
    ${lib.optionalString (cfg.claude.enable && cfg.claude.package == null) (externalWrapperFor {
      agentName = "claude";
      binName = "claude";
      inherit (cfg.claude) autoMode defaultArgs;
    })}
    ${lib.optionalString (cfg.antigravity.enable && cfg.antigravity.package == null) (externalWrapperFor {
      agentName = "antigravity";
      binName = "agy";
      inherit (cfg.antigravity) autoMode defaultArgs;
    })}
    ${lib.optionalString (cfg.opencode.enable && cfg.opencode.package == null) (externalWrapperFor {
      agentName = "opencode";
      binName = "opencode";
      inherit (cfg.opencode) autoMode defaultArgs;
    })}
  '';

  terminalCommonSnippet = ''
    # jean-claude-code terminal tab topic and status helpers
    export JCC_TAB_WORKING_SYMBOL=${lib.escapeShellArg cfg.terminal.workingSymbol}
    export JCC_TAB_WAITING_SYMBOL=${lib.escapeShellArg cfg.terminal.waitingSymbol}

    agent-topic() {
      if [ "$#" -lt 1 ]; then
        echo "Usage: agent-topic <topic|--clear>" >&2
        return 1
      fi
      if [ "$1" = "--clear" ]; then
        unset JCC_TAB_TOPIC
        "${agentTabBin}" restore
        return 0
      fi
      export JCC_TAB_TOPIC="$*"
      "${agentTabBin}" plain "$*"
    }

    _jcc_prompt_title() {
      if [ -n "''${JCC_TAB_TOPIC:-}" ]; then
        "${agentTabBin}" plain "$JCC_TAB_TOPIC" >/dev/null 2>&1 || true
      elif [ -n "''${TMUX:-}" ]; then
        tmux set -p allow-passthrough on >/dev/null 2>&1 || true
        printf '\033Ptmux;\033\033]0;%s\007\033\\' "''${PWD##*/}"
      elif [ "''${TERM:-dumb}" != "dumb" ]; then
        printf '\033]0;%s\007' "''${PWD##*/}"
      fi
    }
  '';

  bashTitleSnippet = terminalCommonSnippet + ''
    _jcc_strip_ps1_seq() {
      local s="$1" open="$2" close="$3" before rest after
      while [[ "$s" == *"$open"*"$close"* ]]; do
        before="''${s%%"$open"*}"
        rest="''${s#*"$open"}"
        after="''${rest#*"$close"}"
        s="''${before}''${after}"
      done
      printf '%s' "$s"
    }

    if [ -n "''${PS1:-}" ]; then
      PS1="$(_jcc_strip_ps1_seq "$PS1" '\[\e]0;' '\a\]')"
      PS1="$(_jcc_strip_ps1_seq "$PS1" '\[\033]0;' '\007\]')"
      PS1="$(_jcc_strip_ps1_seq "$PS1" '\[\033]2;' '\007\]')"
      PS1="$(_jcc_strip_ps1_seq "$PS1" '\[\e]2;' '\a\]')"
    fi

    case ";''${PROMPT_COMMAND:-};" in
      *";_jcc_prompt_title;"*) ;;
      *) PROMPT_COMMAND="_jcc_prompt_title''${PROMPT_COMMAND:+;''${PROMPT_COMMAND}}" ;;
    esac
  '';

  zshTitleSnippet = terminalCommonSnippet + ''
    autoload -Uz add-zsh-hook
    add-zsh-hook precmd _jcc_prompt_title
  '';

  bashTitleActive = cfg.terminal.enable && cfg.terminal.shellIntegration.enableBash;
  zshTitleActive = cfg.terminal.enable && cfg.terminal.shellIntegration.enableZsh;
in
{
  config = lib.mkIf cfg.enable {
    home.packages = lib.optional cfg.terminal.enable cfg._internal.agentTabPackage;

    programs.bash.initExtra = lib.mkIf (config.programs.bash.enable && (hasExternalWrappers || bashTitleActive)) (
      lib.optionalString hasExternalWrappers externalWrappersSnippet
      + lib.optionalString bashTitleActive bashTitleSnippet
    );
    programs.zsh.initContent = lib.mkIf (config.programs.zsh.enable && (hasExternalWrappers || zshTitleActive)) (
      lib.optionalString hasExternalWrappers externalWrappersSnippet
      + lib.optionalString zshTitleActive zshTitleSnippet
    );

    programs.tmux.extraConfig = lib.mkIf (cfg.terminal.enable && cfg.terminal.configureTmux && config.programs.tmux.enable) (
      lib.mkAfter ''

        # jean-claude-code: allow OSC passthrough to host terminal tab bar
        set -g allow-passthrough on
      ''
    );
  };
}
