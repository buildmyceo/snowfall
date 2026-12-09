#!/usr/bin/env bash
set -euo pipefail

# Snowfall One-Command Installer for macOS
# Works either locally from the cloned repo (`./install.sh`)
# or standalone (`curl -fsSLO https://raw.githubusercontent.com/<owner>/<repo>/main/install.sh && chmod +x install.sh && ./install.sh`).

REPO_SLUG="${SNOWFALL_REPO:-buildmyceo/snowfall}"
INSTALL_DIR="${SNOWFALL_INSTALL_DIR:-/Applications}"
TARGET_APP="$INSTALL_DIR/Snowfall.app"

find_local_root() {
  if [[ -f "./Package.swift" && -x "./scripts/build_app.sh" ]]; then
    pwd
    return 0
  fi
  local script_path="$0"
  if [[ -n "${BASH_VERSION:-}" && -n "${BASH_SOURCE[0]:-}" ]]; then
    script_path="${BASH_SOURCE[0]}"
  fi
  local dir
  dir="$(cd "$(dirname "$script_path")" 2>/dev/null && pwd || true)"
  if [[ -n "$dir" && -f "$dir/Package.swift" && -x "$dir/scripts/build_app.sh" ]]; then
    echo "$dir"
    return 0
  fi
  return 1
}

install_app_bundle() {
  local src_app="$1"
  echo "Installing Snowfall.app -> $TARGET_APP"
  pkill -TERM -x Snowfall >/dev/null 2>&1 || true
  sleep 0.5
  mkdir -p "$INSTALL_DIR"
  rm -rf "$TARGET_APP"
  ditto "$src_app" "$TARGET_APP"
  xattr -cr "$TARGET_APP" >/dev/null 2>&1 || true
  echo "Launching Snowfall..."
  open "$TARGET_APP"
}

print_christmas_banner() {
  local W=$'\033[1;97m'
  local R=$'\033[1;91m'
  local G=$'\033[1;92m'
  local Y=$'\033[1;93m'
  local Z=$'\033[0m'

  echo ""
  echo "  ${W}*  ${R}*  ${G}*  ${Y}*  ${W}*  ${R}*  ${G}*  ${Y}*  ${W}*  ${R}*  ${G}*  ${Y}*  ${W}*  ${R}*  ${G}*  ${Y}*  ${W}*${Z}"
  echo ""
  printf "            ${R}█   █ ${W} ███  ${G}████  ${Y}████  ${R}█   █${Z}\n"
  printf "            ${R}█   █ ${W}█   █ ${G}█   █ ${Y}█   █ ${R} █ █ ${Z}\n"
  printf "            ${R}█████ ${W}█████ ${G}████  ${Y}████  ${R}  █  ${Z}\n"
  printf "            ${R}█   █ ${W}█   █ ${G}█     ${Y}█     ${R}  █  ${Z}\n"
  printf "            ${R}█   █ ${W}█   █ ${G}█     ${Y}█     ${R}  █  ${Z}\n"
  echo ""
  printf "  ${G} ████ ${R}█   █ ${Y}████  ${W}███ ${G} ████ ${R}█████ ${Y}█   █ ${W} ███  ${G} ████${Z}\n"
  printf "  ${G}█     ${R}█   █ ${Y}█   █ ${W} █  ${G}█     ${R}  █   ${Y}██ ██ ${W}█   █ ${G}█    ${Z}\n"
  printf "  ${G}█     ${R}█████ ${Y}████  ${W} █  ${G} ███  ${R}  █   ${Y}█ █ █ ${W}█████ ${G} ███ ${Z}\n"
  printf "  ${G}█     ${R}█   █ ${Y}█  █  ${W} █  ${G}    █ ${R}  █   ${Y}█   █ ${W}█   █ ${G}    █${Z}\n"
  printf "  ${G} ████ ${R}█   █ ${Y}█   █ ${W}███ ${G}████  ${R}  █   ${Y}█   █ ${W}█   █ ${G}████ ${Z}\n"
  echo ""
  printf "               ${R}████  ${W} ███  ${G}████  ${Y}█████${Z}\n"
  printf "               ${R}█   █ ${W}█   █ ${G}█   █ ${Y}█    ${Z}\n"
  printf "               ${R}████  ${W}█████ ${G}████  ${Y}████ ${Z}\n"
  printf "               ${R}█   █ ${W}█   █ ${G}█   █ ${Y}█    ${Z}\n"
  printf "               ${R}████  ${W}█   █ ${G}████  ${Y}█████${Z}\n"
  echo ""
  echo "  ${Y}*  ${G}*  ${R}*  ${W}*  ${Y}*  ${G}*  ${R}*  ${W}*  ${Y}*  ${G}*  ${R}*  ${W}*  ${Y}*  ${G}*  ${R}*  ${W}*  ${Y}*${Z}"
  echo ""
}

echo "=== Snowfall macOS Setup ==="

if LOCAL_ROOT="$(find_local_root)"; then
  echo "Found local Snowfall source at $LOCAL_ROOT"
  cd "$LOCAL_ROOT"
  chmod +x scripts/build_app.sh scripts/generate_icon.swift
  if [[ ! -d "$LOCAL_ROOT/dist/Snowfall.app" ]]; then
    ./scripts/build_app.sh
  else
    NEWEST_SRC="$(find Sources Package.swift -type f -newer "$LOCAL_ROOT/dist/Snowfall.app/Contents/MacOS/Snowfall" 2>/dev/null | head -n 1 || true)"
    if [[ -n "$NEWEST_SRC" ]]; then
      ./scripts/build_app.sh
    fi
  fi
  install_app_bundle "$LOCAL_ROOT/dist/Snowfall.app"
else
  TMP_DIR="$(mktemp -d)"
  trap 'rm -rf "$TMP_DIR"' EXIT

  ZIP_URL="https://github.com/${REPO_SLUG}/releases/latest/download/Snowfall-macOS.zip"
  echo "Checking prebuilt release from $REPO_SLUG..."
  if curl -fsSL -o "$TMP_DIR/Snowfall-macOS.zip" "$ZIP_URL"; then
    ditto -x -k "$TMP_DIR/Snowfall-macOS.zip" "$TMP_DIR/unzipped"
    if [[ -d "$TMP_DIR/unzipped/Snowfall.app" ]]; then
      install_app_bundle "$TMP_DIR/unzipped/Snowfall.app"
    fi
  fi

  if [[ ! -d "$TMP_DIR/unzipped/Snowfall.app" ]]; then
    echo "Prebuilt release not found yet; building from source..."
    if ! command -v swift >/dev/null 2>&1; then
      echo "Swift toolchain not found. Triggering Apple Command Line Tools install..."
      xcode-select --install || true
      echo "Finish the Command Line Tools prompt, then re-run this command."
      exit 1
    fi
    git clone --depth 1 "https://github.com/${REPO_SLUG}.git" "$TMP_DIR/repo"
    cd "$TMP_DIR/repo"
    chmod +x scripts/build_app.sh scripts/generate_icon.swift
    ./scripts/build_app.sh
    install_app_bundle "$TMP_DIR/repo/dist/Snowfall.app"
  fi
fi

echo "Done! Snowfall is running and installed in $TARGET_APP."
print_christmas_banner
