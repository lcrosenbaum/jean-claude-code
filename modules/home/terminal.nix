# @relation(REQ-TERM-001, scope=file)
# @relation(REQ-TERM-002, scope=file)
# @relation(REQ-TERM-004, scope=file)
# @relation(REQ-TERM-006, scope=file)
{ config, lib, ... }:
let
  cfg = config.programs.agents;
  agentTabBin = lib.getExe cfg._internal.agentTabPackage;
  agentWrapBin = lib.getExe cfg._internal.agentWrapperPackage;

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
        "${agentWrapBin}" ${lib.escapeShellArg agentName} "$_jcc_real" --auto-mode ${if autoMode then "1" else "0"} --tab-enable 1 ${lib.escapeShellArgs extraFlags} -- "$@"
      }
    '';

  commonSnippet = ''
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
      "${agentTabBin}" rename "$*"
    }

    _jcc_prompt_title() {
      if [ -n "''${JCC_TAB_TOPIC:-}" ]; then
        "${agentTabBin}" set-status waiting >/dev/null 2>&1 || true
      elif [ -n "''${TMUX:-}" ]; then
        tmux set -p allow-passthrough on >/dev/null 2>&1 || true
        printf '\033Ptmux;\033\033]0;%s\007\033\\' "''${PWD##*/}"
      elif [ "''${TERM:-dumb}" != "dumb" ]; then
        printf '\033]0;%s\007' "''${PWD##*/}"
      fi
    }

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

  bashSnippet = commonSnippet + ''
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

  zshSnippet = commonSnippet + ''
    autoload -Uz add-zsh-hook
    add-zsh-hook precmd _jcc_prompt_title
  '';
in
{
  config = lib.mkIf (cfg.enable && cfg.terminal.enable) {
    home.packages = [ cfg._internal.agentTabPackage ];

    programs.bash.initExtra = lib.mkIf (cfg.terminal.shellIntegration.enableBash && config.programs.bash.enable) bashSnippet;
    programs.zsh.initContent = lib.mkIf (cfg.terminal.shellIntegration.enableZsh && config.programs.zsh.enable) zshSnippet;

    programs.tmux.extraConfig = lib.mkIf (cfg.terminal.configureTmux && config.programs.tmux.enable) (
      lib.mkAfter ''

        # jean-claude-code: allow OSC passthrough to host terminal tab bar
        set -g allow-passthrough on
      ''
    );
  };
}
