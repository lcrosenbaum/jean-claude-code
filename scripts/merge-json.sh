#!/usr/bin/env bash
# @relation(REQ-ARCH-006, scope=file)
# @relation(REQ-EXT-007, scope=file)
# Deep-merge a declarative JSON overlay into a writable target JSON file,
# optionally resolving runtime secret files and pruning previously managed keys.
# Usage: merge-json [--manifest <file>] [--secrets-spec <file>] <target-file> <overlay-json-file> [mode]

set -euo pipefail

manifest=""
secrets_spec=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --manifest)
      manifest="${2:-}"
      shift 2
      ;;
    --secrets-spec)
      secrets_spec="${2:-}"
      shift 2
      ;;
    --)
      shift
      break
      ;;
    -*)
      echo "merge-json: unknown option: $1" >&2
      exit 1
      ;;
    *)
      break
      ;;
  esac
done

if [ "$#" -lt 2 ] || [ "$#" -gt 3 ]; then
  echo "Usage: $0 [--manifest <file>] [--secrets-spec <file>] <target-file> <overlay-json-file> [mode]" >&2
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
eff_tmp="$(mktemp "${target_dir}/.jcc-merge-eff.XXXXXX")"
next_tmp="$(mktemp "${target_dir}/.jcc-merge-next.XXXXXX")"
out_tmp="$(mktemp "${target_dir}/.jcc-merge-out.XXXXXX")"
paths_tmp="$(mktemp "${target_dir}/.jcc-merge-paths.XXXXXX")"
manifest_tmp=""

cleanup() {
  rm -f "$base_tmp" "$eff_tmp" "$next_tmp" "$out_tmp" "$paths_tmp"
  if [ -n "$manifest_tmp" ]; then
    rm -f "$manifest_tmp"
  fi
}
trap cleanup EXIT

cp "$overlay" "$eff_tmp"

# Resolve runtime secret files (never stored in /nix/store).
set_kv_at_path() {
  local tpath="$1"
  local key="$2"
  local val="$3"
  jq --argjson path "$tpath" --arg k "$key" --arg v "$val" \
    'setpath($path + [$k]; $v)' "$eff_tmp" >"$next_tmp"
  mv "$next_tmp" "$eff_tmp"
}

merge_json_at_path() {
  local tpath="$1"
  local jfile="$2"
  jq --argjson path "$tpath" --slurpfile j "$jfile" \
    'setpath($path; (getpath($path) // {}) * $j[0])' "$eff_tmp" >"$next_tmp"
  mv "$next_tmp" "$eff_tmp"
}

parse_env_file_into() {
  local tpath="$1"
  local efile="$2"
  local line key val first last
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    # Trim leading whitespace.
    line="${line#"${line%%[![:space:]]*}"}"
    case "$line" in
      ""|\#*) continue ;;
    esac
    case "$line" in
      export[[:space:]]*)
        line="${line#export}"
        line="${line#"${line%%[![:space:]]*}"}"
        ;;
    esac
    case "$line" in
      *=*) ;;
      *) continue ;;
    esac
    key="${line%%=*}"
    val="${line#*=}"
    # Trim trailing whitespace on key.
    key="${key%"${key##*[![:space:]]}"}"
    [ -n "$key" ] || continue
    if [ "${#val}" -ge 2 ]; then
      first="${val:0:1}"
      last="${val: -1}"
      if { [ "$first" = '"' ] && [ "$last" = '"' ]; } || { [ "$first" = "'" ] && [ "$last" = "'" ]; }; then
        val="${val:1:${#val}-2}"
      fi
    fi
    set_kv_at_path "$tpath" "$key" "$val"
  done <"$efile"
}

if [ -n "$secrets_spec" ] && [ -f "$secrets_spec" ]; then
  entry_count="$(jq '(.entries // []) | length' "$secrets_spec")"
  if [ "$entry_count" -gt 0 ]; then
    mode="0600"
  fi

  idx=0
  while [ "$idx" -lt "$entry_count" ]; do
    entry="$(jq -c --argjson i "$idx" '.entries[$i]' "$secrets_spec")"
    tpath="$(printf '%s' "$entry" | jq -c '.targetPath')"

    while IFS= read -r efile; do
      [ -n "$efile" ] || continue
      if [ -r "$efile" ]; then
        parse_env_file_into "$tpath" "$efile"
      else
        echo "merge-json: warning: envFile not readable, skipping: $efile" >&2
      fi
    done < <(printf '%s' "$entry" | jq -r '(.envFiles // [])[]')

    while IFS= read -r jfile; do
      [ -n "$jfile" ] || continue
      if [ -r "$jfile" ] && jq -e 'type == "object"' "$jfile" >/dev/null 2>&1; then
        merge_json_at_path "$tpath" "$jfile"
      else
        echo "merge-json: warning: jsonFile missing or invalid JSON object, skipping: $jfile" >&2
      fi
    done < <(printf '%s' "$entry" | jq -r '(.jsonFiles // [])[]')

    while IFS= read -r sitem; do
      [ -n "$sitem" ] || continue
      skey="$(printf '%s' "$sitem" | jq -r '.key')"
      sfile="$(printf '%s' "$sitem" | jq -r '.file')"
      sprefix="$(printf '%s' "$sitem" | jq -r '.prefix // ""')"
      if [ -r "$sfile" ]; then
        sval="$(tr -d '\r' <"$sfile")"
        set_kv_at_path "$tpath" "$skey" "${sprefix}${sval}"
      else
        echo "merge-json: warning: secret file not readable, skipping: $sfile" >&2
      fi
    done < <(printf '%s' "$entry" | jq -c '(.secretMap // [])[]')

    idx=$((idx + 1))
  done
fi

jq -S '[ paths(scalars or type == "array" or (type == "object" and length == 0)) | select(length > 0) ]' \
  "$eff_tmp" >"$paths_tmp"

eff_len="$(jq 'length' "$eff_tmp")"
has_manifest=0
if [ -n "$manifest" ] && [ -f "$manifest" ]; then
  has_manifest=1
fi

if [ ! -e "$target" ] && [ ! -L "$target" ] && [ "$eff_len" -eq 0 ] && [ "$has_manifest" -eq 0 ]; then
  exit 0
fi

if [ -L "$target" ]; then
  if [ -f "$target" ] && jq -e 'type == "object"' "$target" >/dev/null 2>&1; then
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

if [ "$has_manifest" -eq 1 ] && jq -e 'type == "array"' "$manifest" >/dev/null 2>&1; then
  jq -S --slurpfile old "$manifest" --slurpfile new "$paths_tmp" '
    def prune_one($p):
      if ($p | length) == 0 then .
      else
        delpaths([$p]) |
        if ($p | length) > 1 then
          ($p[0:-1]) as $parent |
          if (getpath($parent) | type == "object" and length == 0) then
            prune_one($parent)
          else .
          end
        else .
        end
      end;
    ($old[0] - $new[0]) as $stale |
    reduce $stale[] as $p (.; prune_one($p))
  ' "$base_tmp" >"$next_tmp"
  mv "$next_tmp" "$base_tmp"
fi

jq -S -s '.[0] * .[1]' "$base_tmp" "$eff_tmp" >"$out_tmp"
chmod "$mode" "$out_tmp"
mv "$out_tmp" "$target"

if [ -n "$manifest" ]; then
  manifest_dir="$(dirname "$manifest")"
  mkdir -p "$manifest_dir"
  chmod 700 "$manifest_dir" 2>/dev/null || true
  manifest_tmp="$(mktemp "${manifest_dir}/.jcc-manifest.XXXXXX")"
  cp "$paths_tmp" "$manifest_tmp"
  chmod 0600 "$manifest_tmp"
  mv "$manifest_tmp" "$manifest"
  manifest_tmp=""
fi
