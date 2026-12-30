#!/usr/bin/env bash
# @relation(REQ-ARCH-006, scope=file)
# Deep-merge a declarative JSON overlay into a writable target JSON file.
# Usage: merge-json <target-file> <overlay-json-file> [mode]

set -euo pipefail

if [ "$#" -lt 2 ] || [ "$#" -gt 3 ]; then
  echo "Usage: $0 <target-file> <overlay-json-file> [mode]" >&2
  exit 1
fi

target="$1"
overlay="$2"
mode="${3:-0644}"

if [ ! -f "$overlay" ]; then
  echo "merge-json: overlay file not found: $overlay" >&2
  exit 1
fi

target_dir="$(dirname "$target")"
mkdir -p "$target_dir"

base_tmp="$(mktemp "${target_dir}/.jcc-merge-base.XXXXXX")"
out_tmp="$(mktemp "${target_dir}/.jcc-merge-out.XXXXXX")"
cleanup() {
  rm -f "$base_tmp" "$out_tmp"
}
trap cleanup EXIT

if [ -L "$target" ]; then
  if [ -f "$target" ] && jq -e . "$target" >/dev/null 2>&1; then
    cp "$target" "$base_tmp"
  else
    printf '{}\n' >"$base_tmp"
  fi
  rm -f "$target"
elif [ -f "$target" ]; then
  if [ ! -s "$target" ]; then
    printf '{}\n' >"$base_tmp"
  elif jq -e 'type == "object"' "$target" >/dev/null 2>&1; then
    cp "$target" "$base_tmp"
  else
    ts="$(date +%Y%m%d%H%M%S)"
    backup="${target}.bak.${ts}"
    cp "$target" "$backup"
    echo "merge-json: backed up invalid JSON at $target to $backup" >&2
    printf '{}\n' >"$base_tmp"
  fi
else
  printf '{}\n' >"$base_tmp"
fi

jq -S -s '.[0] * .[1]' "$base_tmp" "$overlay" >"$out_tmp"
chmod "$mode" "$out_tmp"
mv "$out_tmp" "$target"
