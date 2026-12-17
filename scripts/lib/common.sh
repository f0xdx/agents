# Common helper library for repository maintenance scripts.
#
# This file is meant to be sourced by Bash scripts under `scripts/` and must
# not be marked executable.

#######################################
# Print an error message to STDERR.
# Arguments:
#   Message parts to print.
# Outputs:
#   Writes formatted error message to STDERR.
#######################################
err() {
  printf 'Error: %s\n' "$*" >&2
}

#######################################
# Resolve and change into the Git repository root directory.
# Returns:
#   0 on success, non-zero if `cd` fails.
#######################################
enter_repo_root() {
  local root_dir
  root_dir="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
  cd "${root_dir}" || return 1
}

#######################################
# Update a sub-flake's lockfile and optionally the root flake lockfile.
# Globals:
#   SKIP_ROOT_LOCK_UPDATE (optional, set to "1" to skip root `nix flake update`)
# Arguments:
#   $1 - Relative path to the sub-flake directory.
# Outputs:
#   Writes status messages to STDOUT.
#######################################
update_flake_locks() {
  local flake_dir="$1"

  echo "Updating flake locks..."
  nix flake update --flake "./${flake_dir}"
  if [[ "${SKIP_ROOT_LOCK_UPDATE:-0}" != "1" ]]; then
    nix flake update
  fi
}
