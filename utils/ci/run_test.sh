#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SOURCE_RUNTIME_DIR="${LUNARVIM_RUNTIME_DIR:-"$HOME/.local/share/lunarvim"}"
export LUNARVIM_BASE_DIR="${LUNARVIM_BASE_DIR:-"$SCRIPT_DIR"}"
export LVIM_TEST_ENV=true

TMP_ROOT="$(mktemp -d)"
cleanup() {
  rm -rf "$TMP_ROOT"
}
trap cleanup EXIT

# Isolate runtime, config, cache, and XDG state so tests never mutate user dirs
export LUNARVIM_RUNTIME_DIR="$TMP_ROOT/runtime"
export LUNARVIM_CONFIG_DIR="$TMP_ROOT/config"
export LUNARVIM_CACHE_DIR="$TMP_ROOT/cache"
export XDG_CONFIG_HOME="$TMP_ROOT/xdg-config"
export XDG_DATA_HOME="$TMP_ROOT/xdg-data"
export XDG_STATE_HOME="$TMP_ROOT/xdg-state"
export XDG_CACHE_HOME="$TMP_ROOT/xdg-cache"

mkdir -p \
  "$LUNARVIM_RUNTIME_DIR/site/pack/lazy" \
  "$LUNARVIM_CONFIG_DIR" \
  "$LUNARVIM_CACHE_DIR" \
  "$XDG_CONFIG_HOME" \
  "$XDG_DATA_HOME" \
  "$XDG_STATE_HOME" \
  "$XDG_CACHE_HOME"

if [ -d "$SOURCE_RUNTIME_DIR/site/pack/lazy/opt" ]; then
  cp -a "$SOURCE_RUNTIME_DIR/site/pack/lazy/opt" "$LUNARVIM_RUNTIME_DIR/site/pack/lazy/opt"
else
  printf "error: lazy plugins directory not found at %s/site/pack/lazy/opt\n" "$SOURCE_RUNTIME_DIR" >&2
  exit 1
fi

printf "test_root: %s\ncache_dir: %s\nconfig_dir: %s\n" "$TMP_ROOT" "$LUNARVIM_CACHE_DIR" "$LUNARVIM_CONFIG_DIR"

lvim() {
  nvim -u "$LUNARVIM_BASE_DIR/tests/minimal_init.lua" --cmd "set runtimepath+=$LUNARVIM_BASE_DIR" "$@"
}

if [ -n "${1:-}" ]; then
  lvim --headless -c "lua require('plenary.busted').run('$1')"
else
  lvim --headless -c "PlenaryBustedDirectory $LUNARVIM_BASE_DIR/tests/specs { minimal_init = '$LUNARVIM_BASE_DIR/tests/minimal_init.lua', sequential = true }"
fi
