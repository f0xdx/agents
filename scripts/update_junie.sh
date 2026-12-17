#!/usr/bin/env bash
set -euo pipefail

# Update the Junie agent flake metadata and lockfiles from JetBrains release
# manifests.
#
# Usage:
#   scripts/update_junie.sh
#
# Environment:
#   SKIP_ROOT_LOCK_UPDATE - Set to "1" to skip updating the root flake.lock.

SCRIPT_DIR="$(dirname "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(cd "${SCRIPT_DIR}" && pwd)"
readonly SCRIPT_DIR

# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

readonly FLAKE_DIR="pkgs/agents/junie"
readonly METADATA_FILE="${FLAKE_DIR}/metadata.json"
readonly UPDATE_INFO_URL="https://raw.githubusercontent.com/jetbrains-junie/junie/main/update-info.jsonl"

TMP_JSONL=""

#######################################
# Remove temporary files on script exit.
# Globals:
#   TMP_JSONL
#######################################
cleanup() {
  if [[ -n "${TMP_JSONL}" ]]; then
    rm -f "${TMP_JSONL}"
  fi
}

#######################################
# Extract download URL and SHA-256 JSON object for a target platform.
# Arguments:
#   $1 - Upstream platform identifier (e.g., linux-amd64).
#   $2 - Target release version.
#   $3 - Path to the downloaded JSONL manifest file.
# Outputs:
#   Writes compact JSON `{url, sha256}` to STDOUT.
# Returns:
#   0 on success, 1 if the platform entry is missing.
#######################################
get_platform_info() {
  local platform="$1"
  local version="$2"
  local jsonl_path="$3"
  local info

  info="$(jq -s -c \
    --arg platform "${platform}" \
    --arg version "${version}" \
    'map(select(.platform == $platform and .version == $version))
      | .[0]
      | select(. != null)
      | {url: .downloadUrl, sha256: .sha256}' \
    "${jsonl_path}" 2>/dev/null || true)"

  if [[ -z "${info}" || "${info}" == "null" ]]; then
    err "Failed to extract metadata for platform ${platform}"
    return 1
  fi
  printf '%s\n' "${info}"
}

#######################################
# Fetch latest Junie metadata, write metadata.json, and refresh flake locks.
#######################################
main() {
  local version linux_amd64 linux_aarch64 macos_aarch64

  enter_repo_root
  trap cleanup EXIT

  TMP_JSONL="$(mktemp)"
  if ! curl -fsSL "${UPDATE_INFO_URL}" -o "${TMP_JSONL}"; then
    err "Failed to fetch update info from ${UPDATE_INFO_URL}"
    exit 1
  fi

  # Extract latest version from the last line of the JSONL manifest.
  version="$(tail -n 1 "${TMP_JSONL}" | jq -r '.version // empty' 2>/dev/null || true)"
  if [[ -z "${version}" || "${version}" == "null" ]]; then
    err "Could not extract version from ${UPDATE_INFO_URL}"
    exit 1
  fi
  echo "Latest version detected: ${version}"

  echo "Generating ${METADATA_FILE}..."
  linux_amd64="$(get_platform_info "linux-amd64" "${version}" "${TMP_JSONL}")"
  linux_aarch64="$(get_platform_info "linux-aarch64" "${version}" "${TMP_JSONL}")"
  macos_aarch64="$(get_platform_info "macos-aarch64" "${version}" "${TMP_JSONL}")"

  if [[ -z "${linux_amd64}" || -z "${linux_aarch64}" || -z "${macos_aarch64}" ]]; then
    err "Failed to extract metadata for all platforms"
    exit 1
  fi

  jq -n \
    --arg version "${version}" \
    --argjson linux_amd64 "${linux_amd64}" \
    --argjson linux_aarch64 "${linux_aarch64}" \
    --argjson macos_aarch64 "${macos_aarch64}" \
    '{
      version: $version,
      systems: {
        "x86_64-linux": $linux_amd64,
        "aarch64-linux": $linux_aarch64,
        "aarch64-darwin": $macos_aarch64
      },
      acp: {
        registryId: "junie",
        mode: "internal",
        command: "junie",
        args: ["--acp=true"],
        env: {}
      }
    }' > "${METADATA_FILE}"

  echo "metadata.json updated successfully to version ${version}!"
  update_flake_locks "${FLAKE_DIR}"
  echo "Junie metadata and locks updated successfully."
}

main "$@"
