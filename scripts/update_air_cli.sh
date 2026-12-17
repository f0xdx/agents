#!/usr/bin/env bash
set -euo pipefail

# Update the JetBrains Air CLI flake metadata and lockfiles from stable release
# checksums.
#
# Usage:
#   scripts/update_air_cli.sh
#
# Environment:
#   SKIP_ROOT_LOCK_UPDATE - Set to "1" to skip updating the root flake.lock.

SCRIPT_DIR="$(dirname "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(cd "${SCRIPT_DIR}" && pwd)"
readonly SCRIPT_DIR

# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

readonly FLAKE_DIR="pkgs/tools/air-cli"
readonly METADATA_FILE="${FLAKE_DIR}/metadata.json"
readonly DOWNLOAD_BASE="https://download.jetbrains.com/air-cli"
readonly VERSION_URL="${DOWNLOAD_BASE}/stable/version.txt"

#######################################
# Resolve archive URL and SHA-256 JSON object for a target platform.
# Globals:
#   DOWNLOAD_BASE
# Arguments:
#   $1 - Target OS (linux, darwin).
#   $2 - Target architecture (x86_64, arm64).
#   $3 - Normalized release version.
#   $4 - Contents of checksums.txt (may be empty).
# Outputs:
#   Writes JSON `{url, sha256}` to STDOUT.
# Returns:
#   0 on success, 1 if no valid SHA-256 checksum can be resolved.
#######################################
get_platform_info() {
  local os="$1"
  local arch="$2"
  local version="$3"
  local checksums="$4"
  local archive="air-cli_${version}_${os}_${arch}.tar.gz"
  local url="${DOWNLOAD_BASE}/${version}/${archive}"
  local sha256=""
  local per_file_checksum

  if [[ -n "${checksums}" ]]; then
    sha256="$(awk -v f="${archive}" \
      'length($1) == 64 && $1 ~ /^[0-9a-fA-F]+$/ && ($2 == f || $2 == "*" f) { print $1; exit }' \
      <<< "${checksums}")"
  fi

  if [[ -z "${sha256}" ]]; then
    if per_file_checksum="$(curl -fsSL "${url}.sha256" 2>/dev/null)"; then
      sha256="$(awk 'length($1) == 64 && $1 ~ /^[0-9a-fA-F]+$/ { print $1; exit }' \
        <<< "${per_file_checksum}")"
    fi
  fi

  if [[ -z "${sha256}" ]]; then
    err "Failed to resolve SHA-256 checksum for ${archive}"
    return 1
  fi

  jq -n --arg url "${url}" --arg sha256 "${sha256}" '{url: $url, sha256: $sha256}'
}

#######################################
# Fetch latest Air CLI metadata, write metadata.json, and refresh flake locks.
#######################################
main() {
  local version checksums_url checksums
  local linux_x86_64 linux_arm64 darwin_arm64

  enter_repo_root

  echo "Fetching latest JetBrains Air CLI version..."
  if ! version="$(curl -fsSL "${VERSION_URL}" | tr -d '[:space:]')"; then
    err "Failed to fetch version from ${VERSION_URL}"
    exit 1
  fi

  version="${version#v}"
  if [[ -z "${version}" ]]; then
    err "Empty version received from ${VERSION_URL}"
    exit 1
  fi
  echo "Latest version detected: ${version}"

  checksums_url="${DOWNLOAD_BASE}/${version}/checksums.txt"
  echo "Fetching checksums from ${checksums_url}..."
  checksums="$(curl -fsSL "${checksums_url}" 2>/dev/null || true)"

  echo "Generating ${METADATA_FILE}..."
  linux_x86_64="$(get_platform_info "linux" "x86_64" "${version}" "${checksums}")"
  linux_arm64="$(get_platform_info "linux" "arm64" "${version}" "${checksums}")"
  darwin_arm64="$(get_platform_info "darwin" "arm64" "${version}" "${checksums}")"

  if [[ -z "${linux_x86_64}" || -z "${linux_arm64}" || -z "${darwin_arm64}" ]]; then
    err "Failed to extract metadata for all platforms"
    exit 1
  fi

  jq -n \
    --arg version "${version}" \
    --argjson linux_x86_64 "${linux_x86_64}" \
    --argjson linux_arm64 "${linux_arm64}" \
    --argjson darwin_arm64 "${darwin_arm64}" \
    '{
      version: $version,
      systems: {
        "x86_64-linux": $linux_x86_64,
        "aarch64-linux": $linux_arm64,
        "aarch64-darwin": $darwin_arm64
      }
    }' > "${METADATA_FILE}"

  echo "metadata.json updated successfully to version ${version}!"
  update_flake_locks "${FLAKE_DIR}"
  echo "Air CLI metadata and locks updated successfully."
}

main "$@"
