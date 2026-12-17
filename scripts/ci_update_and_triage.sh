#!/usr/bin/env bash
set -euo pipefail

# Automated CI flake update, build verification, AI failure analysis,
# single-issue management, and candidate fix Draft PR generator.
#
# Usage:
#   scripts/ci_update_and_triage.sh [--dry-run]
#
# Environment:
#   GITHUB_TOKEN / GH_TOKEN - GitHub API token for issue and PR operations.
#   GITHUB_REPOSITORY_OWNER - Handle to cc/assign on failure issues (default: f0xdx).
#   GITHUB_ACTIONS          - Set to "true" in GitHub Actions to enable pushing.
#   PUSH_CHANGES            - Set to "1" to push commits outside GitHub Actions.
#   AI_API_URL              - Optional OpenAI-compatible chat completions endpoint.
#   AI_API_KEY              - API key for AI_API_URL.
#   AI_MODEL                - Model name for AI triage (default: gpt-4o).

SCRIPT_DIR="$(dirname "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(cd "${SCRIPT_DIR}" && pwd)"
readonly SCRIPT_DIR

# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

readonly AUTHOR_HANDLE="${GITHUB_REPOSITORY_OWNER:-f0xdx}"
readonly ISSUE_LABEL="flake-update-failure"
readonly GITHUB_API_TOKEN="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
readonly AI_API_URL="${AI_API_URL:-}"
readonly AI_API_KEY="${AI_API_KEY:-}"
readonly AI_MODEL="${AI_MODEL:-gpt-4o}"

readonly FLAKES=(
  "junie:pkgs/agents/junie:scripts/update_junie.sh"
  "cortex-code:pkgs/agents/cortex-code:scripts/update_cortex_code.sh"
  "codex-acp:pkgs/acp/codex-acp:scripts/update_codex_acp.sh"
  "air-cli:pkgs/tools/air-cli:scripts/update_air_cli.sh"
)

DRY_RUN=0
WORK_DIR=""
UPDATED_FLAKES=()
UNCHANGED_FLAKES=()
FAILED_FLAKES=()
COMMITS_CREATED=0

#######################################
# Print CLI usage information.
# Outputs:
#   Writes usage text to STDOUT.
#######################################
usage() {
  cat <<'EOF'
Usage: scripts/ci_update_and_triage.sh [OPTIONS]

Options:
  --dry-run   Run updates and checks without pushing or mutating GitHub issues/PRs
  -h, --help  Show this help message
EOF
}

#######################################
# Parse command-line arguments.
# Globals:
#   DRY_RUN (modified)
# Arguments:
#   CLI arguments passed to the script.
#######################################
parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dry-run)
        DRY_RUN=1
        shift
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        err "Unknown option: $1"
        exit 1
        ;;
    esac
  done
}

#######################################
# Remove temporary working directory on script exit.
# Globals:
#   WORK_DIR
#######################################
cleanup() {
  if [[ -n "${WORK_DIR}" ]]; then
    rm -rf "${WORK_DIR}"
  fi
}

#######################################
# Print current UTC timestamp.
# Outputs:
#   Writes formatted timestamp (YYYY-MM-DD HH:MM:SS UTC) to STDOUT.
#######################################
utc_timestamp() {
  date -u '+%Y-%m-%d %H:%M:%S UTC'
}

#######################################
# Join arguments with ", ".
# Arguments:
#   Items to join.
# Outputs:
#   Writes comma-separated list to STDOUT.
#######################################
join_by_comma() {
  local first=1
  local item

  for item in "$@"; do
    if [[ "${first}" -eq 1 ]]; then
      printf '%s' "${item}"
      first=0
    else
      printf ', %s' "${item}"
    fi
  done
  printf '\n'
}

#######################################
# Read a file's contents if it exists, otherwise emit nothing.
# Arguments:
#   $1 - File path.
# Outputs:
#   Writes file content to STDOUT if readable.
#######################################
read_file_or_empty() {
  local path="$1"
  if [[ -f "${path}" ]]; then
    printf '%s\n' "$(<"${path}")"
  fi
}

#######################################
# Configure default Git bot identity when running outside dry-run mode.
# Globals:
#   DRY_RUN
#######################################
configure_git_identity() {
  local git_name git_email

  if [[ "${DRY_RUN}" -eq 1 ]]; then
    return 0
  fi

  git_name="$(git config user.name || true)"
  if [[ -z "${git_name}" ]]; then
    git config user.name "github-actions[bot]"
  fi

  git_email="$(git config user.email || true)"
  if [[ -z "${git_email}" ]]; then
    git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
  fi
}

#######################################
# Update, check, build, and optionally commit a single sub-flake in isolation.
# Globals:
#   WORK_DIR
#   DRY_RUN
#   COMMITS_CREATED (modified)
#   UPDATED_FLAKES (modified)
#   UNCHANGED_FLAKES (modified)
#   FAILED_FLAKES (modified)
# Arguments:
#   $1 - Flake package attribute name.
#   $2 - Relative sub-flake directory path.
#   $3 - Relative update script path.
#######################################
update_single_flake() {
  local name="$1"
  local dir="$2"
  local script="$3"
  local log_file="${WORK_DIR}/${name}.log"
  local meta_file="${dir}/metadata.json"
  local old_version new_version dir_status commit_msg
  local failed_stage=""

  old_version="$(jq -r '.version // "unknown"' "${meta_file}" 2>/dev/null || echo "unknown")"
  echo "=================================================================="
  echo "Processing flake: ${name} (${dir}, current version: ${old_version})"
  echo "=================================================================="

  : > "${log_file}"

  echo "---> Step 1/3: Running ${script}..." | tee -a "${log_file}"
  if ! SKIP_ROOT_LOCK_UPDATE=1 bash "${script}" >> "${log_file}" 2>&1; then
    failed_stage="metadata-update"
  fi

  if [[ -z "${failed_stage}" ]]; then
    echo "---> Step 2/3: Running nix flake check ./${dir}..." | tee -a "${log_file}"
    if ! nix flake check "./${dir}" >> "${log_file}" 2>&1; then
      failed_stage="flake-check"
    fi
  fi

  if [[ -z "${failed_stage}" ]]; then
    echo "---> Step 3/3: Building .#${name}..." | tee -a "${log_file}"
    if ! nix build ".#${name}" --no-link --print-build-logs >> "${log_file}" 2>&1; then
      failed_stage="nix-build"
    fi
  fi

  if [[ -n "${failed_stage}" ]]; then
    echo "FAILURE: ${name} failed during stage '${failed_stage}'."
    FAILED_FLAKES+=("${name}:${dir}:${failed_stage}:${script}")
    git checkout -- "${dir}" 2>/dev/null || true
    git clean -fd "${dir}" 2>/dev/null || true
    return 0
  fi

  new_version="$(jq -r '.version // "unknown"' "${meta_file}" 2>/dev/null || echo "unknown")"
  dir_status="$(git status --porcelain "${dir}")"

  if [[ -n "${dir_status}" ]]; then
    if [[ "${old_version}" != "${new_version}" ]]; then
      commit_msg="chore(${name}): update to version ${new_version}"
      UPDATED_FLAKES+=("${name} (${old_version} -> ${new_version})")
    else
      commit_msg="chore(${name}): update flake.lock"
      UPDATED_FLAKES+=("${name} (lockfile updated, v${new_version})")
    fi

    if [[ "${DRY_RUN}" -eq 1 ]]; then
      echo "[DRY-RUN] Would commit: ${commit_msg}"
      git checkout -- "${dir}" 2>/dev/null || true
    else
      git add "${dir}"
      git commit -m "${commit_msg}"
      COMMITS_CREATED=$((COMMITS_CREATED + 1))
      echo "Committed: ${commit_msg}"
    fi
  else
    echo "No changes for ${name} (up to date at ${new_version})."
    UNCHANGED_FLAKES+=("${name} (v${new_version})")
  fi
}

#######################################
# Refresh the root flake.lock and verify the root flake.
# Globals:
#   WORK_DIR
#   DRY_RUN
#   COMMITS_CREATED (modified)
#######################################
update_root_lock() {
  local log_file="${WORK_DIR}/root.log"
  local lock_status

  echo "=================================================================="
  echo "Updating root flake.lock and running root nix flake check..."
  echo "=================================================================="

  if nix flake update > "${log_file}" 2>&1 && nix flake check >> "${log_file}" 2>&1; then
    lock_status="$(git status --porcelain flake.lock)"
    if [[ -n "${lock_status}" ]]; then
      if [[ "${DRY_RUN}" -eq 1 ]]; then
        echo "[DRY-RUN] Would commit: chore(flake): update root flake.lock"
        git checkout -- flake.lock 2>/dev/null || true
      else
        git add flake.lock
        git commit -m "chore(flake): update root flake.lock"
        COMMITS_CREATED=$((COMMITS_CREATED + 1))
      fi
    fi
  else
    echo "Warning: Root flake update/check encountered an issue; reverting root flake.lock." >&2
    git checkout -- flake.lock 2>/dev/null || true
  fi
}

#######################################
# Push created commits to origin/main when running in CI or explicitly enabled.
# Globals:
#   COMMITS_CREATED
#   DRY_RUN
#   GITHUB_ACTIONS (optional)
#   PUSH_CHANGES (optional)
#######################################
push_commits_if_needed() {
  if [[ "${COMMITS_CREATED}" -le 0 || "${DRY_RUN}" -eq 1 ]]; then
    return 0
  fi

  if [[ "${GITHUB_ACTIONS:-false}" == "true" || "${PUSH_CHANGES:-0}" == "1" ]]; then
    echo "Pushing ${COMMITS_CREATED} commit(s) to origin/main..."
    git push origin HEAD:main
  else
    echo "Created ${COMMITS_CREATED} local commit(s). Set PUSH_CHANGES=1 to push outside GitHub Actions."
  fi
}

#######################################
# Write a fallback log-based triage JSON report when AI analysis is unavailable.
# Arguments:
#   $1 - Flake name.
#   $2 - Failed stage name.
#   $3 - Fallback remediation Markdown string.
#   $4 - Destination JSON path.
#######################################
write_fallback_ai_report() {
  local name="$1"
  local stage="$2"
  local remediation="$3"
  local out_json="$4"

  jq -n \
    --arg root_cause "Automated update for \`${name}\` failed during stage \`${stage}\`." \
    --arg remediation "${remediation}" \
    '{
      root_cause: $root_cause,
      suggested_remediation: $remediation,
      can_autofix: false,
      commit_message: "",
      files: []
    }' > "${out_json}"
}

#######################################
# Analyze a flake failure via an OpenAI-compatible endpoint, or write a fallback
# log-based report when AI triage is unconfigured or fails.
# Globals:
#   WORK_DIR
#   AI_API_URL
#   AI_API_KEY
#   AI_MODEL
# Arguments:
#   $1 - Flake name.
#   $2 - Sub-flake directory.
#   $3 - Failed stage.
#   $4 - Update script path.
#######################################
analyze_failure_with_ai() {
  local name="$1"
  local dir="$2"
  local stage="$3"
  local script="$4"
  local log_file="${WORK_DIR}/${name}.log"
  local out_json="${WORK_DIR}/${name}_ai.json"
  local log_tail script_content pkg_content meta_content fallback_remediation
  local system_prompt user_prompt payload response_file http_code parsed_json
  local body_preview

  log_tail="$(tail -n 120 "${log_file}" 2>/dev/null || true)"
  script_content="$(read_file_or_empty "${script}")"
  pkg_content="$(read_file_or_empty "${dir}/package.nix")"
  meta_content="$(read_file_or_empty "${dir}/metadata.json")"

  fallback_remediation="$(cat <<EOF
* Inspect the captured build/update log below for \`${name}\`.
* Run \`nix run .#update-${name}\` and \`nix build .#${name}\` locally inside \`nix develop\` to reproduce.
* Verify upstream release endpoints in \`${script}\` and archive layout in \`${dir}/package.nix\`.
EOF
)"

  if [[ -z "${AI_API_URL}" || -z "${AI_API_KEY}" ]]; then
    echo "AI triage not configured (set AI_API_URL and AI_API_KEY to enable); using log-based report for ${name}."
    write_fallback_ai_report "${name}" "${stage}" "${fallback_remediation}" "${out_json}"
    return 0
  fi

  system_prompt="$(cat <<'EOF'
You are an expert Nix Flake maintainer for an open-source collection of AI agent CLIs, ACP adapters, and agent tools.
Analyze the provided CI flake update/build failure and return a strict JSON object with the following schema:
{
  "root_cause": "Clear explanation of what broke (e.g., upstream URL changed, JSON manifest schema changed, archive binary layout changed, or hash mismatch).",
  "suggested_remediation": "Markdown bullet list (using '*' for bullets and no leading bold text) explaining how to fix the issue.",
  "can_autofix": true or false (set true ONLY if you have high confidence in a concrete code change to the update script or package.nix that resolves the failure),
  "commit_message": "fix(<flake>): concise conventional commit message (if can_autofix is true, else empty string)",
  "files": [
    {
      "path": "relative path (MUST be either the flake's update script under scripts/ or <flake-dir>/package.nix)",
      "content": "complete, full replacement content of the file"
    }
  ]
}
EOF
)"

  user_prompt="$(cat <<EOF
Flake Name: ${name}
Flake Directory: ${dir}
Failed Stage: ${stage}

--- Current ${script} ---
${script_content}

--- Current ${dir}/package.nix ---
${pkg_content}

--- Current ${dir}/metadata.json ---
${meta_content}

--- Failure Log (last 120 lines) ---
${log_tail}
EOF
)"

  payload="$(jq -n \
    --arg model "${AI_MODEL}" \
    --arg sys "${system_prompt}" \
    --arg usr "${user_prompt}" \
    '{
      model: $model,
      temperature: 0.1,
      response_format: { type: "json_object" },
      messages: [
        { role: "system", content: $sys },
        { role: "user", content: $usr }
      ]
    }')"

  response_file="${WORK_DIR}/${name}_models_resp.json"
  http_code="$(curl -sS -w "%{http_code}" -o "${response_file}" \
    -X POST "${AI_API_URL}" \
    -H "Content-Type: application/json" \
    -H "Authorization: Bearer ${AI_API_KEY}" \
    -d "${payload}" || echo "000")"

  if [[ "${http_code}" == "200" ]] \
    && parsed_json="$(jq -ce '
      .choices[0].message.content
      | strings
      | sub("^\\s*```[a-zA-Z]*\\s*"; "")
      | sub("\\s*```\\s*$"; "")
      | fromjson
      | select(type == "object" and (.root_cause | type == "string") and (.root_cause | length > 0))
    ' "${response_file}" 2>/dev/null)"; then
    jq '.' <<< "${parsed_json}" > "${out_json}"
    echo "AI triage analysis succeeded for ${name}."
  else
    body_preview="$(head -c 200 "${response_file}" 2>/dev/null | tr '\r\n' ' ' || true)"
    echo "Warning: AI triage endpoint returned HTTP ${http_code} with invalid/non-JSON analysis for ${name} (body preview: ${body_preview}). Falling back to log-based report." >&2
    write_fallback_ai_report "${name}" "${stage}" "${fallback_remediation}" "${out_json}"
  fi
}

#######################################
# Apply allowed AI-proposed file replacements and print count of applied files.
# Arguments:
#   $1 - Sub-flake directory.
#   $2 - Update script path.
#   $3 - Path to AI analysis JSON file.
# Outputs:
#   Writes count of applied files to STDOUT; skipped-path warnings to STDERR.
#######################################
apply_ai_file_patches() {
  local dir="$1"
  local script="$2"
  local ai_json="$3"
  local entries_raw file_entry fpath fcontent
  local applied_count=0

  entries_raw="$(jq -c '.files[]' "${ai_json}")"
  if [[ -n "${entries_raw}" ]]; then
    while IFS= read -r file_entry; do
      fpath="$(jq -r '.path // empty' <<< "${file_entry}")"
      fcontent="$(jq -r '.content // empty' <<< "${file_entry}")"

      # Strictly restrict AI modifications to the target flake's script or directory.
      if [[ "${fpath}" == "${script}" || "${fpath}" == "${dir}/"* ]] && [[ -n "${fcontent}" ]]; then
        printf '%s\n' "${fcontent}" > "${fpath}"
        if [[ "${fpath}" == scripts/*.sh ]]; then
          chmod +x "${fpath}"
        fi
        applied_count=$((applied_count + 1))
      else
        echo "Skipping disallowed or empty AI file path: ${fpath}" >&2
      fi
    done <<< "${entries_raw}"
  fi

  printf '%s\n' "${applied_count}"
}

#######################################
# Create or update a candidate Draft Fix PR when AI proposes an autofix patch.
# Globals:
#   WORK_DIR
#   DRY_RUN
#   AUTHOR_HANDLE
# Arguments:
#   $1 - Flake name.
#   $2 - Sub-flake directory.
#   $3 - Update script path.
#   $4 - Tracking GitHub issue number.
#######################################
attempt_candidate_fix_pr() {
  local name="$1"
  local dir="$2"
  local script="$3"
  local issue_num="$4"
  local ai_json="${WORK_DIR}/${name}_ai.json"
  local pr_url_file="${WORK_DIR}/${name}_pr_url.txt"
  local can_autofix file_count base_branch fix_branch commit_msg
  local applied_count repo_status verify_log fix_verified
  local pr_body_file verify_badge root_cause remediation existing_pr pr_url

  can_autofix="$(jq -r '.can_autofix // false' "${ai_json}")"
  file_count="$(jq -r '(.files // []) | length' "${ai_json}")"

  if [[ "${can_autofix}" != "true" || "${file_count}" -eq 0 ]]; then
    return 0
  fi

  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "[DRY-RUN] Would create/update candidate fix branch fix/flake-update-${name} and open Draft PR."
    return 0
  fi

  base_branch="$(git rev-parse --abbrev-ref HEAD)"
  fix_branch="fix/flake-update-${name}"
  commit_msg="$(jq -r --arg def "fix(${name}): automated AI candidate fix for flake update" '
    if (.commit_message // "") != "" then .commit_message else $def end
  ' "${ai_json}")"

  git checkout -B "${fix_branch}"

  applied_count="$(apply_ai_file_patches "${dir}" "${script}" "${ai_json}")"
  if [[ "${applied_count}" -eq 0 ]]; then
    git checkout "${base_branch}"
    return 0
  fi

  fix_verified="false"
  verify_log="${WORK_DIR}/${name}_fix_verify.log"
  if SKIP_ROOT_LOCK_UPDATE=1 bash "${script}" > "${verify_log}" 2>&1 \
    && nix flake check "./${dir}" >> "${verify_log}" 2>&1 \
    && nix build ".#${name}" --no-link --print-build-logs >> "${verify_log}" 2>&1; then
    fix_verified="true"
  fi

  repo_status="$(git status --porcelain)"
  if [[ -z "${repo_status}" ]]; then
    git checkout "${base_branch}"
    return 0
  fi

  git add "${script}" "${dir}"
  git commit -m "${commit_msg}"
  git push --force origin "HEAD:refs/heads/${fix_branch}"

  pr_body_file="${WORK_DIR}/${name}_pr_body.md"
  if [[ "${fix_verified}" == "true" ]]; then
    verify_badge="Passed (\`update_${name}\`, \`nix flake check\`, and \`nix build .#${name}\` succeeded in CI)"
  else
    verify_badge="Needs manual adjustment (candidate patch generated by AI, but CI build verification still failed)"
  fi

  root_cause="$(jq -r '.root_cause' "${ai_json}")"
  remediation="$(jq -r '.suggested_remediation' "${ai_json}")"

  cat <<EOF > "${pr_body_file}"
## Automated AI Candidate Fix for \`${name}\`

cc @${AUTHOR_HANDLE}
Refs #${issue_num}

### Root Cause Analysis

${root_cause}

### Verification Status

* CI Verification: ${verify_badge}

### Suggested Remediation Notes

${remediation}
EOF

  existing_pr="$(gh pr list --head "${fix_branch}" --state open --json number --jq '.[0].number // empty' 2>/dev/null || true)"
  if [[ -n "${existing_pr}" ]]; then
    gh pr edit "${existing_pr}" --title "${commit_msg}" --body-file "${pr_body_file}" >/dev/null
    pr_url="$(gh pr view "${existing_pr}" --json url --jq '.url')"
  else
    pr_url="$(gh pr create --draft --base "main" --head "${fix_branch}" --title "${commit_msg}" --body-file "${pr_body_file}")"
  fi

  printf '%s\n' "${pr_url}" > "${pr_url_file}"
  git checkout "${base_branch}"
}

#######################################
# Generate the Markdown body for the daily failure tracking issue.
# Globals:
#   WORK_DIR
#   AUTHOR_HANDLE
#   FAILED_FLAKES
#   UPDATED_FLAKES
#   UNCHANGED_FLAKES
#   GITHUB_SERVER_URL (optional)
#   GITHUB_REPOSITORY (optional)
#   GITHUB_RUN_ID (optional)
# Arguments:
#   $1 - Comma-separated list of failing flake names.
#   $2 - Destination Markdown file path.
#######################################
build_failure_issue_body() {
  local failed_list_str="$1"
  local issue_body_file="$2"
  local timestamp run_url updated_list unchanged_list
  local entry name dir stage script ai_json log_file log_tail

  timestamp="$(utc_timestamp)"
  run_url=""
  if [[ -n "${GITHUB_SERVER_URL:-}" && -n "${GITHUB_REPOSITORY:-}" && -n "${GITHUB_RUN_ID:-}" ]]; then
    run_url="${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}"
  fi

  {
    echo "## Automated Daily Flake Update Failure"
    echo ""
    echo "cc @${AUTHOR_HANDLE}"
    echo ""
    echo "One or more Nix flakes failed during the daily automated update and verification workflow."
    echo ""
    echo "### Run Summary"
    echo ""
    echo "* Timestamp (UTC): ${timestamp}"
    if [[ -n "${run_url}" ]]; then
      echo "* Workflow Run: [View GitHub Actions Run](${run_url})"
    fi
    echo "* Failing Flakes: ${failed_list_str}"
    if [[ ${#UPDATED_FLAKES[@]} -gt 0 ]]; then
      updated_list="$(join_by_comma "${UPDATED_FLAKES[@]}")"
      echo "* Successfully Updated Flakes: ${updated_list}"
    fi
    if [[ ${#UNCHANGED_FLAKES[@]} -gt 0 ]]; then
      unchanged_list="$(join_by_comma "${UNCHANGED_FLAKES[@]}")"
      echo "* Unchanged Healthy Flakes: ${unchanged_list}"
    fi
    echo ""

    for entry in "${FAILED_FLAKES[@]}"; do
      IFS=":" read -r name dir stage script <<< "${entry}"
      ai_json="${WORK_DIR}/${name}_ai.json"
      log_file="${WORK_DIR}/${name}.log"
      log_tail="$(tail -n 80 "${log_file}" 2>/dev/null || true)"

      echo "---"
      echo ""
      echo "### Flake: \`${name}\` (\`${dir}\`, Failed Stage: \`${stage}\`)"
      echo ""
      echo "#### Root-Cause Analysis"
      echo ""
      jq -r '.root_cause' "${ai_json}"
      echo ""
      echo "#### Suggested Remediation"
      echo ""
      jq -r '.suggested_remediation' "${ai_json}"
      echo ""
      echo "<details>"
      echo "<summary>Captured Build / Update Log (last 80 lines)</summary>"
      echo ""
      echo '```text'
      printf '%s\n' "${log_tail}"
      echo '```'
      echo "</details>"
      echo ""
    done
  } > "${issue_body_file}"
}

#######################################
# Create or update the single tracking issue for failures and open candidate PRs.
# Globals:
#   WORK_DIR
#   DRY_RUN
#   AUTHOR_HANDLE
#   ISSUE_LABEL
#   FAILED_FLAKES
#######################################
manage_failure_issue() {
  local failed_names=()
  local entry name dir stage script
  local failed_list_str issue_title issue_body_file
  local open_issue_num timestamp created_url pr_url

  for entry in "${FAILED_FLAKES[@]}"; do
    failed_names+=("${entry%%:*}")
  done

  failed_list_str="$(join_by_comma "${failed_names[@]}")"
  issue_title="ci(flakes): automated flake update failure (${failed_list_str})"
  issue_body_file="${WORK_DIR}/issue_body.md"

  build_failure_issue_body "${failed_list_str}" "${issue_body_file}"

  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "=================================================================="
    echo "[DRY-RUN] Generated Issue Title: ${issue_title}"
    echo "[DRY-RUN] Generated Issue Body:"
    cat "${issue_body_file}"
    echo "=================================================================="
    return 0
  fi

  gh label create "${ISSUE_LABEL}" \
    --color "d73a4a" \
    --description "Automated daily flake update failure" \
    --force >/dev/null 2>&1 || true

  open_issue_num="$(gh issue list --label "${ISSUE_LABEL}" --state open --limit 1 --json number --jq '.[0].number // empty')"

  if [[ -n "${open_issue_num}" ]]; then
    timestamp="$(utc_timestamp)"
    echo "Updating existing open issue #${open_issue_num}..."
    gh issue edit "${open_issue_num}" --title "${issue_title}" --body-file "${issue_body_file}"
    gh issue comment "${open_issue_num}" --body "cc @${AUTHOR_HANDLE} — Daily flake update check still failing as of ${timestamp} (${failed_list_str}). Issue description has been updated with the latest analysis and logs."
  else
    echo "Creating new issue with label '${ISSUE_LABEL}'..."
    created_url="$(gh issue create \
      --title "${issue_title}" \
      --body-file "${issue_body_file}" \
      --label "${ISSUE_LABEL}" \
      --assignee "${AUTHOR_HANDLE}" 2>/dev/null \
      || gh issue create \
        --title "${issue_title}" \
        --body-file "${issue_body_file}" \
        --label "${ISSUE_LABEL}")"
    open_issue_num="${created_url##*/}"
    echo "Created issue #${open_issue_num}: ${created_url}"
  fi

  for entry in "${FAILED_FLAKES[@]}"; do
    IFS=":" read -r name dir stage script <<< "${entry}"
    attempt_candidate_fix_pr "${name}" "${dir}" "${script}" "${open_issue_num}"
    if [[ -f "${WORK_DIR}/${name}_pr_url.txt" ]]; then
      pr_url="$(<"${WORK_DIR}/${name}_pr_url.txt")"
      gh issue comment "${open_issue_num}" --body "cc @${AUTHOR_HANDLE} — Opened/updated a candidate Draft Fix PR for \`${name}\`: ${pr_url}"
    fi
  done
}

#######################################
# Close any open failure tracking issue when all flakes pass.
# Globals:
#   DRY_RUN
#   ISSUE_LABEL
#   GITHUB_API_TOKEN
#######################################
close_resolved_issue_if_open() {
  local open_issue_num timestamp

  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "[DRY-RUN] All flakes healthy. Would close any open '${ISSUE_LABEL}' issue if present."
    return 0
  fi

  if [[ -z "${GITHUB_API_TOKEN}" ]]; then
    return 0
  fi

  open_issue_num="$(gh issue list --label "${ISSUE_LABEL}" --state open --limit 1 --json number --jq '.[0].number // empty' 2>/dev/null || true)"
  if [[ -n "${open_issue_num}" ]]; then
    timestamp="$(utc_timestamp)"
    echo "Closing resolved issue #${open_issue_num}..."
    gh issue comment "${open_issue_num}" --body "All flake updates and builds succeeded in the latest run (${timestamp}). Automatically closing this issue."
    gh issue close "${open_issue_num}"
  fi
}

#######################################
# Orchestrate isolated flake updates, verification, pushing, and failure triage.
# Arguments:
#   CLI arguments passed to the script.
#######################################
main() {
  local item flake_name flake_dir flake_script
  local entry name dir stage script

  enter_repo_root
  parse_args "$@"

  WORK_DIR="$(mktemp -d)"
  trap cleanup EXIT

  configure_git_identity

  for item in "${FLAKES[@]}"; do
    IFS=":" read -r flake_name flake_dir flake_script <<< "${item}"
    update_single_flake "${flake_name}" "${flake_dir}" "${flake_script}"
  done

  update_root_lock
  push_commits_if_needed

  if [[ ${#FAILED_FLAKES[@]} -gt 0 ]]; then
    echo "=================================================================="
    echo "Detected ${#FAILED_FLAKES[@]} flake failure(s). Running AI triage..."
    echo "=================================================================="
    for entry in "${FAILED_FLAKES[@]}"; do
      IFS=":" read -r name dir stage script <<< "${entry}"
      analyze_failure_with_ai "${name}" "${dir}" "${stage}" "${script}"
    done
    manage_failure_issue
    exit 1
  else
    echo "=================================================================="
    echo "All flakes updated and verified cleanly!"
    echo "=================================================================="
    close_resolved_issue_if_open
  fi
}

main "$@"
