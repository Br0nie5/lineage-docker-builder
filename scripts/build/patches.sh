#!/usr/bin/env bash

# Applies local fixes to the source tree, without committing them.
#
# Usage:
#   patches.sh merge   rebuilds $MERGED_PATCHES_DIRECTORY from the device configs' patches and
#                      the user's
#   patches.sh undo    undoes every patch applied by the previous run, and removes the files
#                      listed in $EXTRA_FILES_RECORD_FILE, before 'repo sync' (so repo sees clean
#                      projects)
#   patches.sh apply   applies the merged patches, after breakfast (which fetches the device and
#                      kernel projects on a fresh tree)
#
# A patch is <folder>/<project path>/NNNN-name.patch, a 'git apply' diff relative to that project,
# in $DEVICE_CONFIGS_DIR/patches/<WORK_DIR_NAME> (the device configs') or
# $CUSTOM_DIR/patches/<WORK_DIR_NAME> (the user's). Both folders are optional. A user's patch with
# the same path replaces the device configs', and an empty one disables it.
# A patch whose file name contains "DEBUG" is applied only when IS_DEBUG_MODE=true.
# Each applied patch is copied to $APPLIED_PATCHES_DIRECTORY, so it can be undone on the next run
# even if its file is gone in the meantime.

#############################################
#   Init Script
#############################################

SCRIPT_PATH=$(realpath "$0")
SCRIPT_DIRECTORY=$(dirname "$SCRIPT_PATH")

# shellcheck source=../utils/init_script.sh
source "$SCRIPT_DIRECTORY/../utils/init_script.sh"
# shellcheck source=work_paths.sh
source "$BUILD_DIRECTORY/work_paths.sh"

require DEVICE_CONFIGS_DIR CUSTOM_DIR
require_boolean IS_DEBUG_MODE

DEVICE_PATCHES_DIRECTORY="$DEVICE_CONFIGS_DIR/patches/$WORK_DIR_NAME"
CUSTOM_PATCHES_DIRECTORY="$CUSTOM_DIR/patches/$WORK_DIR_NAME"

#############################################
#   Print the patches below a folder, sorted
# Usage: list_patches <folder>
#############################################

list_patches() {
    find "$1" -type f -name '*.patch' 2>/dev/null | sort || true
}

#############################################
#   Print the merged patches this run applies, sorted: the DEBUG ones only in debug mode
# Usage: list_patches_to_apply
#############################################

list_patches_to_apply() {
    if [[ "$IS_DEBUG_MODE" == true ]]; then
        list_patches "$MERGED_PATCHES_DIRECTORY"
    else
        list_patches "$MERGED_PATCHES_DIRECTORY" | grep -v '/[^/]*DEBUG[^/]*$' || true
    fi
}

#############################################
#   Print the project of a patch: its folder, relative to the patch folder
# Usage: patch_project <patch folder> <patch>
#############################################

patch_project() {
    local directory
    directory="$(dirname "$2")"
    echo "${directory#"$1"/}"
}

#############################################
#   Rebuild the merged patches: the device configs', then the user's on top
# Usage: merge_patches
#############################################

merge_patches() {
    local patch relative
    [[ ! -d "$MERGED_PATCHES_DIRECTORY" ]] || find "$MERGED_PATCHES_DIRECTORY" -delete
    mkdir -p "$MERGED_PATCHES_DIRECTORY"
    [[ ! -d "$DEVICE_PATCHES_DIRECTORY" ]] || cp -r "$DEVICE_PATCHES_DIRECTORY/." "$MERGED_PATCHES_DIRECTORY/"
    [[ ! -d "$CUSTOM_PATCHES_DIRECTORY" ]] || cp -r "$CUSTOM_PATCHES_DIRECTORY/." "$MERGED_PATCHES_DIRECTORY/"
    while IFS= read -r patch; do
        relative="${patch#"$MERGED_PATCHES_DIRECTORY"/}"
        if [[ -f "$DEVICE_PATCHES_DIRECTORY/$relative" ]]; then
            log "INFO" "Disabled by $CUSTOM_PATCHES_DIRECTORY: $relative"
        else
            log "WARNING" "$CUSTOM_PATCHES_DIRECTORY/$relative is empty but the device configs have no such patch to disable (typo, or removed from the device configs)."
        fi
        rm -f "$patch"
    done < <(find "$MERGED_PATCHES_DIRECTORY" -type f -name '*.patch' -empty | sort)
    local merged_count to_apply_count skipped
    merged_count="$(list_patches "$MERGED_PATCHES_DIRECTORY" | wc -l)"
    to_apply_count="$(list_patches_to_apply | wc -l)"
    skipped=""
    [[ "$to_apply_count" -eq "$merged_count" ]] || skipped=" ($((merged_count - to_apply_count)) DEBUG patch(es) skipped: debug mode is off)"
    log "INFO" "Patches: $(list_patches "$DEVICE_PATCHES_DIRECTORY" | wc -l) from $DEVICE_PATCHES_DIRECTORY, $(find "$CUSTOM_PATCHES_DIRECTORY" -type f -name '*.patch' ! -empty 2>/dev/null | wc -l || true) from $CUSTOM_PATCHES_DIRECTORY, $to_apply_count to apply$skipped, in $MERGED_PATCHES_DIRECTORY."
}

#############################################
#   Undo the patches of the previous run, and remove the extra files it copied
# Usage: undo_patches
#############################################

undo_patches() {
    local patch project file
    cd "$SOURCE_DIRECTORY"
    # Undo in reverse order (last applied first), from the saved copies.
    while IFS= read -r patch; do
        project="$(patch_project "$APPLIED_PATCHES_DIRECTORY" "$patch")"
        if [[ -d "$project" ]] && git -C "$project" apply --reverse --check "$patch" 2>/dev/null; then
            git -C "$project" apply --reverse "$patch" && log "INFO" "Undid $(basename "$patch") in $project"
        elif [[ -d "$project" ]]; then
            log "WARNING" "Could not undo $(basename "$patch") in $project (already undone or tree changed); check: git -C $project status"
        fi
        rm -f "$patch"
    done < <(list_patches "$APPLIED_PATCHES_DIRECTORY" | sort -r)
    if [[ -f "$EXTRA_FILES_RECORD_FILE" ]]; then
        while IFS= read -r file; do
            [[ -n "$file" ]] && rm -f "$file" && log "INFO" "Removed $file"
        done < "$EXTRA_FILES_RECORD_FILE"
        rm -f "$EXTRA_FILES_RECORD_FILE"
    fi
    find "$APPLIED_PATCHES_DIRECTORY" -type d -empty -delete 2>/dev/null || true
    # Also undo current patches that are still applied without a saved copy (e.g. applied by an
    # older version of this script).
    while IFS= read -r patch; do
        project="$(patch_project "$MERGED_PATCHES_DIRECTORY" "$patch")"
        if [[ -d "$project" ]] && git -C "$project" apply --reverse --check "$patch" 2>/dev/null; then
            git -C "$project" apply --reverse "$patch" && log "INFO" "Undid $(basename "$patch") in $project"
        fi
    done < <(list_patches "$MERGED_PATCHES_DIRECTORY" | sort -r)
}

#############################################
#   Apply the merged patches, the DEBUG ones only in debug mode
# Usage: apply_patches
#############################################

apply_patches() {
    local patch project
    cd "$SOURCE_DIRECTORY"
    while IFS= read -r patch; do
        project="$(patch_project "$MERGED_PATCHES_DIRECTORY" "$patch")"
        [[ -d "$project" ]] || error_exit "Patch $patch targets $project, which does not exist in the source tree."
        if git -C "$project" apply --reverse --check "$patch" 2>/dev/null; then
            log "INFO" "Already applied: $(basename "$patch") in $project"
        elif git -C "$project" apply --check "$patch"; then
            git -C "$project" apply "$patch" && log "SUCCESS" "Applied $(basename "$patch") in $project"
        else
            error_exit "Patch $patch does not apply to $project (upstream code changed, or the file is damaged). Update or remove it."
        fi
        mkdir -p "$APPLIED_PATCHES_DIRECTORY/$project" && cp "$patch" "$APPLIED_PATCHES_DIRECTORY/$project/"
    done < <(list_patches_to_apply)
}

#############################################
#   Main
#############################################

case "${1:-}" in
    merge) merge_patches ;;
    undo) undo_patches ;;
    apply) apply_patches ;;
    *) error_exit "Usage: patches.sh merge|undo|apply" ;;
esac
