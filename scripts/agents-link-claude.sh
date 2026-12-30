#!/usr/bin/env bash
# @relation(REQ-EXT-002, scope=file)
# Ensure CLAUDE.md is a relative symlink to AGENTS.md inside a repository.
# Usage: agents-link-claude [--link|--if-exists|--init|--install-hook] [dir]

set -euo pipefail

mode="link"
target_dir=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --link)
      mode="link"
      shift
      ;;
    --if-exists)
      mode="if-exists"
      shift
      ;;
    --init)
      mode="init"
      shift
      ;;
    --install-hook)
      mode="install-hook"
      shift
      ;;
    -h|--help)
      cat <<'EOF'
Usage: agents-link-claude [--link|--if-exists|--init|--install-hook] [dir]

Options:
  --link          Link CLAUDE.md -> AGENTS.md (default; fails if AGENTS.md missing)
  --if-exists     Link only if AGENTS.md exists; otherwise exit 0 silently
  --init          Create a starter AGENTS.md if missing, then link CLAUDE.md -> AGENTS.md
  --install-hook  Install idempotent post-checkout and post-merge git hooks
EOF
      exit 0
      ;;
    --)
      shift
      break
      ;;
    -*)
      echo "agents-link-claude: unknown option: $1" >&2
      exit 1
      ;;
    *)
      target_dir="$1"
      shift
      ;;
  esac
done

if [ -n "$target_dir" ]; then
  if [ ! -d "$target_dir" ]; then
    echo "agents-link-claude: directory not found: $target_dir" >&2
    exit 1
  fi
  root="$(cd "$target_dir" && pwd)"
elif git rev-parse --show-toplevel >/dev/null 2>&1; then
  root="$(git rev-parse --show-toplevel)"
else
  root="$PWD"
fi

link_claude() {
  local dir="$1"
  local agents_file="${dir}/AGENTS.md"
  local claude_file="${dir}/CLAUDE.md"

  if [ ! -e "$agents_file" ]; then
    if [ "$mode" = "if-exists" ]; then
      return 0
    fi
    echo "agents-link-claude: AGENTS.md not found in $dir" >&2
    return 1
  fi

  if [ -L "$claude_file" ]; then
    local current_target
    current_target="$(readlink "$claude_file")"
    if [ "$current_target" = "AGENTS.md" ]; then
      return 0
    fi
    ln -sfn "AGENTS.md" "$claude_file"
    return 0
  fi

  if [ -e "$claude_file" ]; then
    echo "agents-link-claude: refusing to overwrite non-symlink file: $claude_file" >&2
    echo "agents-link-claude: merge any unique rules into AGENTS.md and remove CLAUDE.md first." >&2
    return 1
  fi

  ln -s "AGENTS.md" "$claude_file"
}

install_git_hook() {
  local hook_path="$1"
  local marker="# jean-claude-code: link CLAUDE.md -> AGENTS.md"

  if [ -f "$hook_path" ] && grep -qF "$marker" "$hook_path"; then
    return 0
  fi

  if [ ! -f "$hook_path" ]; then
    printf '#!/usr/bin/env sh\n' >"$hook_path"
  fi

  {
    printf '\n%s\n' "$marker"
    printf 'if command -v agents-link-claude >/dev/null 2>&1; then\n'
    printf '  agents-link-claude --if-exists || true\n'
    printf 'fi\n'
  } >>"$hook_path"
  chmod +x "$hook_path"
}

case "$mode" in
  link|if-exists)
    link_claude "$root"
    ;;
  init)
    if [ ! -e "${root}/AGENTS.md" ]; then
      cat >"${root}/AGENTS.md" <<'EOF'
# AGENTS.md

Repository-specific instructions for coding agents.
`CLAUDE.md` is a relative symlink to this file; edit only `AGENTS.md`.
EOF
    fi
    link_claude "$root"
    ;;
  install-hook)
    if ! git -C "$root" rev-parse --git-dir >/dev/null 2>&1; then
      echo "agents-link-claude: not a git repository: $root" >&2
      exit 1
    fi
    git_dir="$(git -C "$root" rev-parse --git-dir)"
    case "$git_dir" in
      /*) ;;
      *) git_dir="${root}/${git_dir}" ;;
    esac
    hooks_dir="${git_dir}/hooks"
    mkdir -p "$hooks_dir"
    install_git_hook "${hooks_dir}/post-checkout"
    install_git_hook "${hooks_dir}/post-merge"
    ;;
esac
