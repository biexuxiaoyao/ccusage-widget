#!/bin/zsh
# env.sh — shared node/ccusage environment probe. SOURCE this, do not execute.
#
# Usage:
#   source "$(dirname "$0")/env.sh"
#
# Sets (idempotent; no side effects beyond these variables):
#   CCUSAGE_ENV_PATH    PATH with common node-manager bin dirs prepended in
#                       front of the historical default base. When no manager
#                       dirs are found, this equals the old hardcoded PATH
#                       byte-for-byte (refresh-usage.sh backward compatibility).
#   CCUSAGE_NODE_BIN    absolute path of the first `node` found, or "" .
#   CCUSAGE_CCUSAGE_BIN absolute path of the first `ccusage` found, or "" .
#
# Probe order (first found wins): nvm, fnm, volta, mise, bun, ~/.npm-global.
# Historical default base (kept as the fallback tail):
#   $HOME/.npm-global/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin

() {
  local -a extra=()
  local d

  # nvm: every installed version, newest first ((on) = sort by mtime).
  if [[ -d "$HOME/.nvm/versions/node" ]]; then
    for d in "$HOME/.nvm/versions/node"/*(N/on); do
      [[ -d "$d/bin" ]] && extra+=("$d/bin")
    done
  fi
  # fnm: default alias first, then every installed version.
  if [[ -d "$HOME/.fnm" ]]; then
    [[ -d "$HOME/.fnm/aliases/default/bin" ]] && extra+=("$HOME/.fnm/aliases/default/bin")
    for d in "$HOME/.fnm/node-versions"/*(N/on); do
      [[ -d "$d/installation/bin" ]] && extra+=("$d/installation/bin")
    done
  fi
  # volta
  [[ -d "$HOME/.volta/bin" ]] && extra+=("$HOME/.volta/bin")
  # mise
  if [[ -d "$HOME/.local/share/mise/installs/node" ]]; then
    for d in "$HOME/.local/share/mise/installs/node"/*(N/on); do
      [[ -d "$d/bin" ]] && extra+=("$d/bin")
    done
  fi
  # bun
  [[ -d "$HOME/.bun/bin" ]] && extra+=("$HOME/.bun/bin")
  # npm global prefix (also in the historical base; dedupe handles overlap).
  [[ -d "$HOME/.npm-global/bin" ]] && extra+=("$HOME/.npm-global/bin")

  # Historical default base — identical to the pre-env.sh hardcoded PATH.
  local base="$HOME/.npm-global/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

  local -A seen=()
  local -a out=()
  for d in "${extra[@]}" "${(@s/:/)base}"; do
    [[ -n "$d" && -z "${seen[$d]:-}" ]] && { seen[$d]=1; out+=("$d") }
  done
  typeset -gU CCUSAGE_ENV_PATH="${(j.:.)out}"

  # Resolve node/ccusage against the extended PATH, then restore the caller's
  # PATH so sourcing stays side-effect free.
  local path_save="$PATH"
  export PATH="$CCUSAGE_ENV_PATH"
  typeset -g CCUSAGE_NODE_BIN="$(command -v node 2>/dev/null || true)"
  typeset -g CCUSAGE_CCUSAGE_BIN="$(command -v ccusage 2>/dev/null || true)"
  export PATH="$path_save"
}
