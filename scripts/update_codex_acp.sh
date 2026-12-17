#!/usr/bin/env bash
set -euo pipefail

# Update the Codex ACP bridge flake metadata and lockfiles from the ACP
# Registry and npm metadata.
#
# Usage:
#   scripts/update_codex_acp.sh
#
# Environment:
#   SKIP_ROOT_LOCK_UPDATE - Set to "1" to skip updating the root flake.lock.

SCRIPT_DIR="$(dirname "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(cd "${SCRIPT_DIR}" && pwd)"
readonly SCRIPT_DIR

# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

readonly FLAKE_DIR="pkgs/acp/codex-acp"
readonly METADATA_FILE="${FLAKE_DIR}/metadata.json"
readonly REGISTRY_URL="https://raw.githubusercontent.com/agentclientprotocol/registry/main/codex-acp/agent.json"
readonly DEFAULT_NPM_PACKAGE="@agentclientprotocol/codex-acp"

#######################################
# Stream a URL and compute its SHA-256 hex digest.
# Arguments:
#   $1 - Remote tarball URL.
# Outputs:
#   Writes 64-character SHA-256 hex digest to STDOUT.
#######################################
compute_url_sha256() {
  local url="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    curl -fsSL "${url}" \
      | sha256sum \
      | awk '{print $1}'
  else
    curl -fsSL "${url}" \
      | shasum -a 256 \
      | awk '{print $1}'
  fi
}

#######################################
# Fetch Codex ACP manifest and npm tarball hash, then update metadata and locks.
#######################################
main() {
  local manifest version npm_package npm_meta_url npm_meta tarball_url sha256

  enter_repo_root

  echo "Fetching latest Codex ACP manifest from ACP Registry..."
  if ! manifest="$(curl -fsSL "${REGISTRY_URL}")"; then
    err "Failed to fetch manifest from ${REGISTRY_URL}"
    exit 1
  fi

  version="$(jq -r '.version // empty' <<< "${manifest}")"
  if [[ -z "${version}" ]]; then
    err "Could not extract version from ${REGISTRY_URL}"
    exit 1
  fi
  echo "Latest version detected: ${version}"

  npm_package="$(jq -r '.distribution.npx.package // empty' <<< "${manifest}" \
    | sed -E 's/@[0-9].*//')"
  if [[ -z "${npm_package}" ]]; then
    npm_package="${DEFAULT_NPM_PACKAGE}"
  fi

  npm_meta_url="https://registry.npmjs.org/${npm_package}/${version}"
  echo "Fetching npm metadata from ${npm_meta_url}..."
  if ! npm_meta="$(curl -fsSL "${npm_meta_url}")"; then
    err "Failed to fetch npm metadata from ${npm_meta_url}"
    exit 1
  fi

  tarball_url="$(jq -r '.dist.tarball // empty' <<< "${npm_meta}")"
  if [[ -z "${tarball_url}" ]]; then
    err "Could not extract tarball URL from ${npm_meta_url}"
    exit 1
  fi

  echo "Computing SHA-256 for ${tarball_url}..."
  sha256="$(compute_url_sha256 "${tarball_url}")"
  if [[ -z "${sha256}" ]]; then
    err "Failed to compute SHA-256 checksum for tarball"
    exit 1
  fi
  echo "Checksum computed: ${sha256}"

  echo "Generating ${METADATA_FILE}..."
  jq -n \
    --arg version "${version}" \
    --arg npm_package "${npm_package}" \
    --arg tarball_url "${tarball_url}" \
    --arg sha256 "${sha256}" \
    '{
      version: $version,
      registryId: "codex-acp",
      npmPackage: $npm_package,
      distribution: {
        type: "npx",
        tarball: $tarball_url,
        sha256: $sha256
      },
      systems: {
        "x86_64-linux": {},
        "aarch64-linux": {},
        "aarch64-darwin": {}
      },
      command: "codex-acp",
      args: [],
      env: {
        "CODEX_PATH": "codex"
      }
    }' > "${METADATA_FILE}"

  echo "metadata.json updated successfully to version ${version}!"
  update_flake_locks "${FLAKE_DIR}"
  echo "Codex ACP metadata and locks updated successfully."
}

main "$@"
