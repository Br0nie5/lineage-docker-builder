#!/usr/bin/env bash

# Pins projects of the source tree to given commits.
#
# Usage:
#   pins.sh check   reads and checks the pins, before the sync, so a malformed line stops the
#                   build at once instead of hours later
#   pins.sh apply   checks out each pinned commit, after breakfast (which fetches the device,
#                   common and kernel projects)
#
# The pins are lineage-<version>.pins in $DEVICE_CONFIGS_DIR/pins (the device configs') and in
# $CUSTOM_DIR/pins (the user's), both optional, one "<project path> <commit>" per line ('#' starts a
# comment). A line of the user's file replaces the device configs' line for the same project, and "tip" as the commit unpins it. A project
# that is not pinned stays at the tip of its branch.
# A pinned commit must be on the project's branch (otherwise the build stops). If it is not the
# tip, the build goes on with a warning, also written to $PIN_WARNINGS_FILE.

#############################################
#   Init Script
#############################################

SCRIPT_PATH=$(realpath "$0")
SCRIPT_DIRECTORY=$(dirname "$SCRIPT_PATH")

# shellcheck source=../utils/init_script.sh
source "$SCRIPT_DIRECTORY/../utils/init_script.sh"
# shellcheck source=work_paths.sh
source "$BUILD_DIRECTORY/work_paths.sh"

require DEVICE_CONFIGS_DIR CUSTOM_DIR LINEAGE_VERSION

DEVICE_PINS_FILE="$DEVICE_CONFIGS_DIR/pins/lineage-$LINEAGE_VERSION.pins"
CUSTOM_PINS_FILE="$CUSTOM_DIR/pins/lineage-$LINEAGE_VERSION.pins"

# Pins by project path: the commit (or "tip"), and where it comes from ("<file> line <n>").
declare -A PIN_COMMIT=() PIN_ORIGIN=()
# Project paths pinned to a commit, sorted.
PINNED_PATHS=()

#############################################
#   Add the pins of a file, if it exists, replacing those of the same projects
# Usage: read_pins_file <file>
#############################################

read_pins_file() {
    local line_number=0 path commit extra
    [[ -f "$1" ]] || return 0
    while IFS=$' \t' read -r path commit extra || [[ -n "$path" ]]; do
        line_number=$((line_number + 1))
        case "$path" in ''|'#'*) continue ;; esac
        [[ -n "$commit" && -z "$extra" ]] && { [[ "$commit" == tip ]] || [[ "$commit" =~ ^[0-9a-fA-F]{7,40}$ ]]; } \
            || error_exit "$1 line $line_number: expected '<project path> <commit hash>' or '<project path> tip', got: $path $commit $extra"
        path="${path%/}"
        PIN_COMMIT[$path]="$commit"
        PIN_ORIGIN[$path]="$1 line $line_number"
    done < "$1"
}

#############################################
#   Read the device configs' pins, then the user's, into PIN_COMMIT, PIN_ORIGIN and PINNED_PATHS
# Usage: load_pins
#############################################

load_pins() {
    local path
    read_pins_file "$DEVICE_PINS_FILE"
    read_pins_file "$CUSTOM_PINS_FILE"
    for path in $(printf '%s\n' "${!PIN_COMMIT[@]}" | sort); do
        [[ "${PIN_COMMIT[$path]}" == tip ]] || PINNED_PATHS+=("$path")
    done
}

#############################################
#   Check out the pinned commit of each pinned project
# Usage: apply_pins
#############################################

apply_pins() {
    local path commit remote branch full tip behind short warning
    : > "$PIN_WARNINGS_FILE"
    if [[ "${#PINNED_PATHS[@]}" -eq 0 ]]; then
        log "INFO" "No pins: every project is at the tip of its branch."
        return 0
    fi
    cd "$SOURCE_DIRECTORY"
    for path in "${PINNED_PATHS[@]}"; do
        commit="${PIN_COMMIT[$path]}"
        [[ -e "$path/.git" ]] || error_exit "${PIN_ORIGIN[$path]}: $path is not a project of the source tree (typo?)."
        [[ "$(git -C "$path" rev-parse --is-shallow-repository)" == false ]] \
            || error_exit "$path is a shallow clone (clone-depth in the manifest): its history is incomplete, so it cannot be pinned."
        # Remote and branch come from the manifest (roomservice included), so the pins file needs no branch.
        IFS=' ' read -r remote branch < <(repo forall "$path" -c 'echo "$REPO_REMOTE $REPO_RREV"') || true
        branch="${branch#refs/heads/}"
        [[ -n "$remote" && -n "$branch" && ! "$branch" =~ ^[0-9a-f]{40}$ && "$branch" != refs/* ]] \
            || error_exit "$path does not follow a branch in the manifest (revision '$branch'), so it cannot be pinned."
        # Tip of the branch: repo sync already fetched it; fetch only if that ref is missing.
        tip="$(git -C "$path" rev-parse --verify -q "refs/remotes/$remote/$branch^{commit}" || true)"
        if [[ -z "$tip" ]]; then
            git -C "$path" fetch -q "$remote" "refs/heads/$branch" || error_exit "Could not fetch $branch of $path from $remote."
            tip="$(git -C "$path" rev-parse FETCH_HEAD)"
        fi
        full="$(git -C "$path" rev-parse --verify -q "$commit^{commit}" || true)"
        [[ -n "$full" ]] || error_exit "$path: commit $commit does not exist (not on $branch, or a typo)."
        git -C "$path" merge-base --is-ancestor "$full" "$tip" \
            || error_exit "$path: commit $commit is not on branch $branch. Use a commit of that branch."
        git -C "$path" diff --quiet HEAD \
            || error_exit "$path has local changes, cannot check out $commit. See: git -C $path status"
        git -C "$path" checkout -q --detach "$full" || error_exit "$path: checkout of $commit failed."
        short="$(git -C "$path" rev-parse --short "$full")"
        behind="$(git -C "$path" rev-list --count "$full..$tip")"
        if [[ "$behind" -eq 0 ]]; then
            log "SUCCESS" "Pinned $path to $short (the tip of $branch)."
        else
            warning="$path at $short: $behind commit(s) behind $branch (tip $(git -C "$path" rev-parse --short "$tip"))"
            echo "$warning" >> "$PIN_WARNINGS_FILE"
            log "WARNING" "Pinned $warning."
        fi
    done
}

#############################################
#   Main
#############################################

load_pins
case "${1:-}" in
    check) log "INFO" "Pins: ${#PINNED_PATHS[@]} project(s) pinned, from $DEVICE_PINS_FILE and $CUSTOM_PINS_FILE when they exist; the others use the tip of their branch." ;;
    apply) apply_pins ;;
    *) error_exit "Usage: pins.sh check|apply" ;;
esac
