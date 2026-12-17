#!/usr/bin/env bash
set -euo pipefail

# This script updates the air-cli flake version and metadata
# Usage: scripts/update_air_cli.sh

# Resolve the directory of the flake relative to the repo root
REPO_ROOT=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
cd "$REPO_ROOT"

FLAKE_DIR="pkgs/tools/air-cli"
METADATA_FILE="$FLAKE_DIR/metadata.json"

DOWNLOAD_BASE="https://download.jetbrains.com/air-cli"
VERSION_URL="$DOWNLOAD_BASE/stable/version.txt"

echo "Fetching latest JetBrains Air CLI version..."
if ! VERSION=$(curl -fsSL "$VERSION_URL" | tr -d '[:space:]'); then
  echo "Error: Failed to fetch version from $VERSION_URL"
  exit 1
fi

VERSION="${VERSION#v}"
if [[ -z "$VERSION" ]]; then
  echo "Error: Empty version received from $VERSION_URL"
  exit 1
fi
echo "Latest version detected: $VERSION"

CHECKSUMS_URL="$DOWNLOAD_BASE/$VERSION/checksums.txt"
echo "Fetching checksums from $CHECKSUMS_URL..."
CHECKSUMS=$(curl -fsSL "$CHECKSUMS_URL" 2>/dev/null || true)

get_platform_info() {
  local os=$1
  local arch=$2
  local archive="air-cli_${VERSION}_${os}_${arch}.tar.gz"
  local url="$DOWNLOAD_BASE/$VERSION/$archive"
  local sha256=""

  if [[ -n "$CHECKSUMS" ]]; then
    sha256=$(printf '%s\n' "$CHECKSUMS" | awk -v f="$archive" 'length($1) == 64 && $1 ~ /^[0-9a-fA-F]+$/ && ($2 == f || $2 == "*" f) { print $1; exit }')
  fi

  if [[ -z "$sha256" ]]; then
    local per_file_checksum
    if per_file_checksum=$(curl -fsSL "${url}.sha256" 2>/dev/null); then
      sha256=$(printf '%s\n' "$per_file_checksum" | awk 'length($1) == 64 && $1 ~ /^[0-9a-fA-F]+$/ { print $1; exit }')
    fi
  fi

  if [[ -z "$sha256" ]]; then
    return 1
  fi

  jq -n --arg url "$url" --arg sha256 "$sha256" '{url: $url, sha256: $sha256}'
}

echo "Generating $METADATA_FILE..."

LINUX_X86_64=$(get_platform_info "linux" "x86_64")
LINUX_ARM64=$(get_platform_info "linux" "arm64")
DARWIN_ARM64=$(get_platform_info "darwin" "arm64")

if [[ -z "$LINUX_X86_64" || -z "$LINUX_ARM64" || -z "$DARWIN_ARM64" ]]; then
  echo "Error: Failed to extract metadata for all platforms"
  exit 1
fi

jq -n \
  --arg version "$VERSION" \
  --argjson linux_x86_64 "$LINUX_X86_64" \
  --argjson linux_arm64 "$LINUX_ARM64" \
  --argjson darwin_arm64 "$DARWIN_ARM64" \
  '{
    version: $version,
    systems: {
      "x86_64-linux": $linux_x86_64,
      "aarch64-linux": $linux_arm64,
      "aarch64-darwin": $darwin_arm64
    }
  }' > "$METADATA_FILE"

echo "metadata.json updated successfully to version $VERSION!"

echo "Updating flake locks..."
nix flake update --flake "./$FLAKE_DIR"
if [[ "${SKIP_ROOT_LOCK_UPDATE:-0}" != "1" ]]; then
  nix flake update
fi

echo "Air CLI metadata and locks updated successfully."
