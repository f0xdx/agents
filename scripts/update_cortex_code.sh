#!/usr/bin/env bash
set -euo pipefail

# Update the Cortex Code agent flake metadata and lockfiles from Snowflake S3
# release manifests.
#
# Usage:
#   scripts/update_cortex_code.sh
#
# Environment:
#   SKIP_ROOT_LOCK_UPDATE - Set to "1" to skip updating the root flake.lock.

SCRIPT_DIR="$(dirname "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(cd "${SCRIPT_DIR}" && pwd)"
readonly SCRIPT_DIR

# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

readonly FLAKE_DIR="pkgs/agents/cortex-code"
readonly METADATA_FILE="${FLAKE_DIR}/metadata.json"
readonly S3_BUCKET="sfc-repo.snowflakecomputing.com"
readonly S3_PREFIX="cortex-code-cli/a4643c4278"
readonly VERSION_URL="https://${S3_BUCKET}/${S3_PREFIX}/stable_version.txt"

#######################################
# URL-encode '+' characters in S3 object keys.
# Arguments:
#   $1 - Input string.
# Outputs:
#   Writes encoded string to STDOUT.
#######################################
urlencode_plus() {
  printf '%s\n' "${1//+/%2B}"
}

#######################################
# Extract package download URL and SHA-256 JSON object from manifest JSON.
# Globals:
#   S3_BUCKET
#   S3_PREFIX
# Arguments:
#   $1 - Target OS (linux, darwin).
#   $2 - Target architecture (amd64, arm64).
#   $3 - URL-encoded release version.
#   $4 - Manifest JSON payload.
# Outputs:
#   Writes JSON `{url, sha256}` to STDOUT.
# Returns:
#   0 on success, 1 if the package entry is missing.
#######################################
get_package_info() {
  local os="$1"
  local arch="$2"
  local encoded_version="$3"
  local manifest="$4"
  local name encoded_name url sha256

  name="$(jq -r --arg os "${os}" --arg arch "${arch}" \
    '.packages[$os][$arch].name // empty' <<< "${manifest}" 2>/dev/null || true)"
  sha256="$(jq -r --arg os "${os}" --arg arch "${arch}" \
    '.packages[$os][$arch].checksum // empty' <<< "${manifest}" 2>/dev/null || true)"

  if [[ -z "${name}" || "${name}" == "null" || -z "${sha256}" || "${sha256}" == "null" ]]; then
    err "Failed to extract metadata for platform ${os}/${arch}"
    return 1
  fi

  encoded_name="$(urlencode_plus "${name}")"
  url="https://${S3_BUCKET}/${S3_PREFIX}/${encoded_version}/${encoded_name}"

  jq -n --arg url "${url}" --arg sha256 "${sha256}" '{url: $url, sha256: $sha256}'
}

#######################################
# Fetch latest Cortex Code metadata, write metadata.json, and refresh locks.
#######################################
main() {
  local version encoded_version manifest_url manifest
  local linux_amd64 linux_arm64 darwin_arm64

  enter_repo_root

  echo "Fetching latest Cortex Code version..."
  if ! version="$(curl -fsSL "${VERSION_URL}" | tr -d '[:space:]')"; then
    err "Failed to fetch version from ${VERSION_URL}"
    exit 1
  fi

  if [[ -z "${version}" ]]; then
    err "Empty version received from ${VERSION_URL}"
    exit 1
  fi
  echo "Latest version is ${version}"

  encoded_version="$(urlencode_plus "${version}")"
  manifest_url="https://${S3_BUCKET}/${S3_PREFIX}/${encoded_version}/manifest.json"
  echo "Fetching manifest from ${manifest_url}..."
  if ! manifest="$(curl -fsSL "${manifest_url}")"; then
    err "Failed to fetch manifest from ${manifest_url}"
    exit 1
  fi

  echo "Generating ${METADATA_FILE}..."
  linux_amd64="$(get_package_info "linux" "amd64" "${encoded_version}" "${manifest}")"
  linux_arm64="$(get_package_info "linux" "arm64" "${encoded_version}" "${manifest}")"
  darwin_arm64="$(get_package_info "darwin" "arm64" "${encoded_version}" "${manifest}")"

  if [[ -z "${linux_amd64}" || -z "${linux_arm64}" || -z "${darwin_arm64}" ]]; then
    err "Failed to extract metadata for all platforms"
    exit 1
  fi

  jq -n \
    --arg version "${version}" \
    --argjson linux_amd64 "${linux_amd64}" \
    --argjson linux_arm64 "${linux_arm64}" \
    --argjson darwin_arm64 "${darwin_arm64}" \
    '{
      version: $version,
      systems: {
        "x86_64-linux": $linux_amd64,
        "aarch64-linux": $linux_arm64,
        "aarch64-darwin": $darwin_arm64
      },
      acp: {
        registryId: "cortex-code",
        mode: "internal",
        command: "cortex-code",
        args: ["acp", "serve"],
        env: {}
      }
    }' > "${METADATA_FILE}"

  echo "metadata.json updated successfully to version ${version}!"
  update_flake_locks "${FLAKE_DIR}"
  echo "Cortex Code metadata and locks updated successfully."
}

main "$@"
