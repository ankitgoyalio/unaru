#!/usr/bin/env bash

set -euo pipefail

if [[ -t 1 ]] && command -v tput >/dev/null 2>&1 && [[ "$(tput colors 2>/dev/null || echo 0)" -ge 8 ]]; then
  BOLD=$(tput bold); DIM=$(tput dim); RESET=$(tput sgr0)
  BLUE=$(tput setaf 4); GREEN=$(tput setaf 2); YELLOW=$(tput setaf 3)
else
  BOLD=""; DIM=""; RESET=""; BLUE=""; GREEN=""; YELLOW=""
fi

TOTAL_STAGES=0

_STAGE_INDEX=0

_clear() {
  [[ -t 1 ]] || return 0
  if command -v tput >/dev/null 2>&1 && tput clear 2>/dev/null; then return 0; fi
  printf '\033[2J\033[3J\033[H'
}

stage() {
  _clear
  _STAGE_INDEX=$((_STAGE_INDEX + 1))
  printf '\n%s%s▸ Stage %s/%s · %s%s\n' \
    "$BOLD" "$BLUE" "$_STAGE_INDEX" "$TOTAL_STAGES" "$1" "$RESET"
}

say()  { printf '  %s\n' "$1"; }
step() { printf '  %s•%s %s\n' "$BLUE" "$RESET" "$1"; }
warn() { printf '  %s⚠ %s%s\n' "$YELLOW" "$1" "$RESET"; }

open_url() {
  local url="$1"
  printf '  %s↗ opening%s %s\n' "$GREEN" "$RESET" "$url"
  open "$url" >/dev/null 2>&1 || warn "couldn't open a browser, so visit it manually: $url"
}

pause() {
  printf '  %s%s%s ' "$DIM" "${1:-Press Enter to continue}" "$RESET"
  read -r _ || true
}

run_wizard() {
  local redirect_url="$1"
  TOTAL_STAGES=3

  stage "Sign in to Kite Connect"
  open_url "https://developers.kite.trade/"
  step "Sign in with your Kite Connect developer email and password. If you need a developer account, choose Sign up, complete registration, and sign in."
  say "If you need to choose a plan, select the free Personal API plan. It is sufficient for Unaru sign-in."
  pause "Press Enter after signing in."

  stage "Create or select a Kite Connect Application"
  step "In My Apps, choose Create New App or open your existing application."
  step "For a new app, enter its name, your Zerodha client ID, and a description. Leave the optional Postback URL blank."
  say "Use this exact Redirect URL for the new app, or verify it on your existing application:"
  say "$redirect_url"
  pause "Press Enter after saving or verifying the Redirect URL."

  stage "Get your API key and secret"
  step "Open your application details in My Apps and find the API Key and API Secret."
  say "Unaru will prompt for both values and save them to ~/.unaru/.env. Both entries are hidden."
  pause "Press Enter when you are ready to enter the credentials."
}

run_wizard "$@"; exit
