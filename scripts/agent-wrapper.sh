#!/usr/bin/env bash
# @relation(REQ-ARCH-007, scope=file)
# Unified CLI wrapper for agy, claude, and opencode.
# Injects auto mode and configured default arguments for interactive sessions
# while leaving subcommands, help/version flags, and explicit overrides untouched.
#
# Usage:
#   jcc-agent-wrap <claude|antigravity|opencode> <real-binary> \
#     [--auto-mode <0|1>] [--tab-enable <0|1>] [--default-arg <arg> ...] -- [user-args...]

set -euo pipefail

if [ "$#" -lt 2 ]; then
  echo "Usage: $0 <claude|antigravity|opencode> <real-binary> [options] -- [args...]" >&2
  exit 1
fi

agent="$1"
real_bin="$2"
shift 2

auto_mode=1
tab_enable=1
default_args=()

while [ "$#" -gt 0 ]; do
  case "$1" in
    --auto-mode)
      auto_mode="${2:-1}"
      shift 2
      ;;
    --tab-enable)
      tab_enable="${2:-1}"
      shift 2
      ;;
    --default-arg)
      default_args+=("${2:-}")
      shift 2
      ;;
    --)
      shift
      break
      ;;
    *)
      echo "jcc-agent-wrap: unknown wrapper option: $1" >&2
      exit 1
      ;;
  esac
done

is_subcommand() {
  local first="${1:-}"
  [ -n "$first" ] || return 1
  case "$agent" in
    antigravity)
      case "$first" in
        acp|agent|agents|changelog|conversations|help|install|login|logout|mcp|mic-serve|models|plugin|plugins|remote-control|update|usage)
          return 0
          ;;
      esac
      ;;
    claude)
      case "$first" in
        agents|attach|auth|auto-mode|doctor|gateway|help|install|logs|mcp|plugin|rm|setup-token|stop|update|upgrade)
          return 0
          ;;
      esac
      ;;
    opencode)
      case "$first" in
        acp|api|auth|debug|help|machine|mcp|mini|models|pair|plugin|reload|run|serve|service|session|stats|uninstall|update|upgrade)
          return 0
          ;;
      esac
      ;;
  esac
  return 1
}

has_help_or_version=0
is_non_interactive=0
has_mode_override=0

for arg in "$@"; do
  case "$arg" in
    -h|--help|-v|--version)
      has_help_or_version=1
      ;;
    -p|--print|--print=*)
      if [ "$agent" = "claude" ] || [ "$agent" = "antigravity" ]; then
        is_non_interactive=1
      fi
      ;;
  esac

  case "$agent" in
    antigravity)
      case "$arg" in
        --mode|--mode=*|--dangerously-skip-permissions)
          has_mode_override=1
          ;;
      esac
      ;;
    claude)
      case "$arg" in
        --permission-mode|--permission-mode=*|--dangerously-skip-permissions|--bare|--safe-mode|--restricted)
          has_mode_override=1
          ;;
      esac
      ;;
    opencode)
      case "$arg" in
        --auto)
          has_mode_override=1
          ;;
      esac
      ;;
  esac
done

is_value_flag() {
  local flag="$1"
  case "$agent" in
    antigravity)
      case "$flag" in
        --add-dir|--agent|--conversation|-r|--resume|--effort|--input-format|--json-schema|--log-file|--mode|--model|--output-format|--print-timeout|--project|--settings|-i|--prompt-interactive|-p|--print|--prompt)
          return 0
          ;;
      esac
      ;;
    claude)
      case "$flag" in
        --add-dir|--agent|--agents|--allowedTools|--allowed-tools|--append-system-prompt|--autocompact|--debug-file|--disallowedTools|--disallowed-tools|--fallback-model|--file|--model|-n|--name|--permission-mode|--permission-prompts|--plugin-dir|--resume|-r|--session-id|--settings|--system-prompt|--system-prompt-file|--tools|-p|--print)
          return 0
          ;;
      esac
      ;;
    opencode)
      case "$flag" in
        --server|--session|-s|--prompt|-p|--completions|--log-level)
          return 0
          ;;
      esac
      ;;
  esac
  return 1
}

find_first_positional() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --)
        return 1
        ;;
      -*)
        if [[ "$1" != *=* ]] && is_value_flag "$1"; then
          shift
          if [ "$#" -gt 0 ]; then
            shift
          fi
        else
          shift
        fi
        ;;
      *)
        printf '%s' "$1"
        return 0
        ;;
    esac
  done
  return 1
}

first_pos="$(find_first_positional "$@" || true)"
if is_subcommand "$first_pos" || [ "$has_help_or_version" -eq 1 ]; then
  exec "$real_bin" "$@"
fi

injected=()
if [ "$auto_mode" = "1" ] && [ "$has_mode_override" -eq 0 ]; then
  case "$agent" in
    antigravity)
      injected+=(--mode auto)
      ;;
    claude)
      injected+=(--permission-mode auto)
      ;;
    opencode)
      injected+=(--auto)
      ;;
  esac
fi

if [ "${#default_args[@]}" -gt 0 ]; then
  injected+=("${default_args[@]}")
fi

if [ "$tab_enable" = "1" ] && [ "$is_non_interactive" -eq 0 ] && command -v agent-tab >/dev/null 2>&1; then
  tty_dev="$(tty 2>/dev/null || true)"
  if [ "$tty_dev" = "not a tty" ]; then
    tty_dev=""
  fi
  export JCC_TAB_TTY="$tty_dev"
  if [ -n "$tty_dev" ] && [ -z "${JCC_TAB_STATE_FILE:-}" ]; then
    uid="$(id -u)"
    safe_tty="$(printf '%s' "$tty_dev" | tr '/:' '__' | tr -cd 'A-Za-z0-9_.-')"
    export JCC_TAB_STATE_FILE="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/jcc-tab-${uid}/${safe_tty}.state"
  fi
  agent-tab init >/dev/null 2>&1 || true
  # shellcheck disable=SC2329
  cleanup_tab() {
    agent-tab restore >/dev/null 2>&1 || true
  }
  trap cleanup_tab EXIT INT TERM
  rc=0
  "$real_bin" "${injected[@]}" "$@" || rc=$?
  exit "$rc"
fi

exec "$real_bin" "${injected[@]}" "$@"
