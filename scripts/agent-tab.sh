#!/usr/bin/env bash
# @relation(REQ-TERM-001, scope=file)
# @relation(REQ-TERM-002, scope=file)
# @relation(REQ-TERM-004, scope=file)
# @relation(REQ-TERM-005, scope=file)
# @relation(REQ-TERM-006, scope=file)
# Cross-agent terminal tab topic and working/waiting status helper.
# Format: "<symbol> <topic>" (no agent tag prefix). Supports tmux DCS passthrough.

set -uo pipefail

working_symbol="${JCC_TAB_WORKING_SYMBOL:-⏳}"
waiting_symbol="${JCC_TAB_WAITING_SYMBOL:-🛑}"

sanitize_text() {
  printf '%s' "$1" | tr -d '\000-\037\177' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//'
}

default_topic() {
  local top=""
  if command -v git >/dev/null 2>&1 && top="$(git rev-parse --show-toplevel 2>/dev/null)"; then
    sanitize_text "$(basename "$top")"
  else
    sanitize_text "$(basename "$PWD")"
  fi
}

state_file_path() {
  if [ -n "${JCC_TAB_STATE_FILE:-}" ]; then
    printf '%s' "$JCC_TAB_STATE_FILE"
    return 0
  fi

  local tty_id=""
  if [ -n "${JCC_TAB_TTY:-}" ]; then
    tty_id="$JCC_TAB_TTY"
  elif [ -t 0 ]; then
    tty_id="$(tty 2>/dev/null || true)"
  elif [ -e /dev/tty ]; then
    tty_id="$(tty </dev/tty 2>/dev/null || true)"
  fi

  if [ -z "$tty_id" ] || [ "$tty_id" = "not a tty" ]; then
    return 1
  fi

  local safe_tty
  safe_tty="$(printf '%s' "$tty_id" | tr '/:' '__' | tr -cd 'A-Za-z0-9_.-')"
  local uid
  uid="$(id -u)"
  local base_dir="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/jcc-tab-${uid}"
  printf '%s/%s.state' "$base_dir" "$safe_tty"
}

read_state_key() {
  local file="$1"
  local wanted="$2"
  [ -f "$file" ] || return 1
  local line key val
  while IFS= read -r line || [ -n "$line" ]; do
    key="${line%%=*}"
    val="${line#*=}"
    if [ "$key" = "$wanted" ]; then
      printf '%s' "$val"
      return 0
    fi
  done <"$file"
  return 1
}

write_state() {
  local topic="$1"
  local status="$2"
  local file
  file="$(state_file_path)" || return 0
  local dir
  dir="$(dirname "$file")"
  mkdir -p "$dir" 2>/dev/null || return 0
  chmod 700 "$dir" 2>/dev/null || true
  local tmp="${file}.tmp.$$"
  {
    printf 'topic=%s\n' "$topic"
    printf 'status=%s\n' "$status"
  } >"$tmp" 2>/dev/null || return 0
  mv "$tmp" "$file" 2>/dev/null || rm -f "$tmp" 2>/dev/null || true
}

resolve_topic() {
  local file=""
  local topic=""
  if file="$(state_file_path 2>/dev/null)" && [ -n "$file" ]; then
    topic="$(read_state_key "$file" topic 2>/dev/null || true)"
  fi
  if [ -z "$topic" ] && [ -n "${JCC_TAB_TOPIC:-}" ]; then
    topic="$JCC_TAB_TOPIC"
  fi
  if [ -z "$topic" ]; then
    topic="$(default_topic)"
  fi
  sanitize_text "$topic"
}

resolve_status() {
  local file=""
  local status=""
  if file="$(state_file_path 2>/dev/null)" && [ -n "$file" ]; then
    status="$(read_state_key "$file" status 2>/dev/null || true)"
  fi
  case "$status" in
    working|waiting) printf '%s' "$status" ;;
    *) printf 'waiting' ;;
  esac
}

emit_title() {
  local raw_title="$1"
  local title
  title="$(sanitize_text "$raw_title")"
  [ -n "$title" ] || return 0

  local target=""
  if [ -n "${JCC_TAB_OUT:-}" ]; then
    target="$JCC_TAB_OUT"
  elif [ -n "${JCC_TAB_TTY:-}" ]; then
    if [ -w "$JCC_TAB_TTY" ] && (: >"$JCC_TAB_TTY") 2>/dev/null; then
      target="$JCC_TAB_TTY"
    else
      return 0
    fi
  elif (: >/dev/tty) 2>/dev/null; then
    target="/dev/tty"
  else
    return 0
  fi

  if [ -n "${TMUX:-}" ]; then
    if [ -z "${JCC_TAB_OUT:-}" ] && command -v tmux >/dev/null 2>&1; then
      tmux set -p allow-passthrough on >/dev/null 2>&1 || true
    fi
    # shellcheck disable=SC1003
    printf '\033Ptmux;\033\033]0;%s\007\033\\' "$title" >"$target" 2>/dev/null || true
  else
    printf '\033]0;%s\007' "$title" >"$target" 2>/dev/null || true
  fi
}

emit_status_title() {
  local status="$1"
  local topic="$2"
  local symbol="$waiting_symbol"
  if [ "$status" = "working" ]; then
    symbol="$working_symbol"
  fi
  emit_title "${symbol} ${topic}"
}

cmd_init() {
  local explicit_topic=""
  if [ "$#" -gt 0 ]; then
    explicit_topic="$(sanitize_text "$*")"
  fi

  local topic=""
  if [ -n "$explicit_topic" ]; then
    topic="$explicit_topic"
  else
    topic="$(resolve_topic)"
  fi

  write_state "$topic" "waiting"
  emit_status_title "waiting" "$topic"
}

cmd_rename() {
  if [ "$#" -lt 1 ]; then
    echo "Usage: agent-tab rename <topic>" >&2
    exit 1
  fi
  local topic
  topic="$(sanitize_text "$*")"
  if [ -z "$topic" ]; then
    echo "agent-tab: topic must not be empty" >&2
    exit 1
  fi
  local status
  status="$(resolve_status)"
  write_state "$topic" "$status"
  emit_status_title "$status" "$topic"
}

cmd_set_status() {
  local status="${1:-waiting}"
  case "$status" in
    working|waiting) ;;
    *) status="waiting" ;;
  esac
  local topic
  topic="$(resolve_topic)"
  write_state "$topic" "$status"
  emit_status_title "$status" "$topic"
}

cmd_restore() {
  local file=""
  if file="$(state_file_path 2>/dev/null)" && [ -n "$file" ]; then
    rm -f "$file" 2>/dev/null || true
  fi
  emit_title "$(sanitize_text "$(basename "$PWD")")"
}

has_writable_target() {
  if [ -n "${JCC_TAB_OUT:-}" ]; then
    return 0
  fi
  if [ -n "${JCC_TAB_TTY:-}" ]; then
    [ -w "$JCC_TAB_TTY" ] && (: >"$JCC_TAB_TTY") 2>/dev/null
    return $?
  fi
  (: >/dev/tty) 2>/dev/null
}

json_escape() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

cmd_hook() {
  local agent="${1:-unknown}"
  local status="${2:-waiting}"
  case "$status" in
    working|waiting) ;;
    *) status="waiting" ;;
  esac
  # Drain stdin non-destructively so upstream agents do not hit SIGPIPE.
  cat >/dev/null 2>&1 || true

  local had_target=0
  if has_writable_target; then
    had_target=1
  fi

  cmd_set_status "$status" >/dev/null 2>&1 || true

  # Fallback for Claude Code when no direct TTY is writable outside tmux.
  if [ "$agent" = "claude" ] && [ "$had_target" -eq 0 ] && [ -z "${TMUX:-}" ]; then
    local topic symbol title escaped_title
    topic="$(resolve_topic)"
    symbol="$waiting_symbol"
    if [ "$status" = "working" ]; then
      symbol="$working_symbol"
    fi
    title="$(sanitize_text "${symbol} ${topic}")"
    if [ -n "$title" ]; then
      escaped_title="$(json_escape "$title")"
      printf '{"terminalSequence":"\\u001b]0;%s\\u0007"}\n' "$escaped_title"
      return 0
    fi
  fi

  # Emit strict empty JSON object for Antigravity protojson and Claude Code hooks.
  printf '{}\n'
  return 0
}

subcmd="${1:-}"
shift || true

case "$subcmd" in
  init)
    cmd_init "$@"
    ;;
  rename)
    cmd_rename "$@"
    ;;
  set-status)
    cmd_set_status "$@"
    ;;
  restore)
    cmd_restore
    ;;
  hook)
    cmd_hook "$@"
    ;;
  -h|--help|"")
    cat <<'EOF'
Usage: agent-tab <command> [args...]

Commands:
  init [topic]                      Initialize tab topic once and emit waiting title
  rename <topic>                    Rename active tab topic, preserving status icon
  set-status <working|waiting>      Update status symbol for the active tab topic
  restore                           Restore plain directory tab title and clear state
  hook <claude|antigravity> <state> Fail-open lifecycle hook adapter (outputs {})
EOF
    ;;
  *)
    echo "agent-tab: unknown command: $subcmd" >&2
    exit 1
    ;;
esac
