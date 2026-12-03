#!/usr/bin/env bash

# Builds LineageOS in the source tree of the version in the build folder, step by step. Safe to re-run:
# it resumes where it stopped. Everything it prints gets a timestamp (time zone of the container)
# and is also appended to $BUILD_LOG_FILE. A run that does not succeed ends with one line naming the
# step it stopped in, whether anything was compiled, and what to do (verdict.sh).
#
# Runs inside the container, started by entrypoint.sh, which loads the settings.

#############################################
#   Init Script
#############################################

SCRIPT_PATH=$(realpath "$0")
SCRIPT_DIRECTORY=$(dirname "$SCRIPT_PATH")

# shellcheck source=../utils/init_script.sh
source "$SCRIPT_DIRECTORY/../utils/init_script.sh"
# shellcheck source=work_paths.sh
source "$BUILD_DIRECTORY/work_paths.sh"
# shellcheck source=verdict.sh
source "$BUILD_DIRECTORY/verdict.sh"

require LINEAGE_MANIFEST_URL LINEAGE_BRANCH DEVICE CCACHE_SIZE GIT_USER_NAME GIT_USER_EMAIL
# IS_DEBUG_MODE: trust the adb keys of $ADB_KEYS_FILE and apply the patches whose name contains "DEBUG".
# WITH_GMS: build with microG. The LineageOS build reads it from the environment.
# SIGN_BUILDS: sign with the user's keys of $SIGNING_KEYS_DIR instead of the public test keys.
require_boolean IS_DEBUG_MODE WITH_GMS SIGN_BUILDS
export WITH_GMS

#############################################
#   Prefix each line of the standard input with the current date and time
# Usage: <command> | add_timestamps
#############################################

# A carriage return also starts a line: repo starts some messages with one ("\r<project>: Shared
# project ... found"), to overwrite its progress line on a terminal. Kept in the line, it sent the
# cursor back over the timestamp, and the message showed without it.
add_timestamps() {
    local line part
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"
        while [[ "$line" == *$'\r'* ]]; do
            part="${line%%$'\r'*}"
            line="${line#*$'\r'}"
            [[ -z "$part" ]] || printf '[%(%F %T)T] %s\n' -1 "$part"
        done
        printf '[%(%F %T)T] %s\n' -1 "$line"
    done
}

#############################################
#   Repeat the warnings of 'pins.sh apply' at the very end of the log, even when the build fails
# Usage: report_pin_warnings
#############################################

report_pin_warnings() {
    [[ -s "$PIN_WARNINGS_FILE" ]] || return 0
    echo
    echo "=== WARNING: $(wc -l < "$PIN_WARNINGS_FILE") project(s) pinned behind the tip of their branch ==="
    sed 's/^/  /' "$PIN_WARNINGS_FILE"
}

#############################################
#   Repeat the warning of 'sync_sources.sh' at the very end of the log, even when the build fails
# Usage: report_sync_warnings
#############################################

report_sync_warnings() {
    [[ -s "$SYNC_WARNINGS_FILE" ]] || return 0
    echo
    echo "=== WARNING: the sync only completed with one job ==="
    sed 's/^/  /' "$SYNC_WARNINGS_FILE"
}

#############################################
#   End the log: repeat the warnings, give the verdict of a run that did not succeed, then wait
#   until every line is written
# Usage: trap finish_log EXIT
#############################################

# The log is written by a background process (add_timestamps | tee). This script is the main
# process of the container: when it exits, every other process of the container is killed at
# once, so without this wait the last lines (the error that stopped the build) could be lost.
finish_log() {
    local exit_status=$?
    report_pin_warnings
    report_sync_warnings
    log_verdict "$exit_status"
    exec >&- 2>&-
    wait "$log_writer_pid" || true
}

#############################################
#   Switch to the shell options the Android build tools expect, and back
# Usage: relax_shell_for_android_tools, then strict_shell_again
#############################################

# envsetup.sh, breakfast and brunch are not written for the strict mode of init_script.sh: they
# need unset variables allowed, failures inside $(...) ignored, and words split on spaces.
relax_shell_for_android_tools() {
    set +u
    shopt -u inherit_errexit
    IFS=$' \t\n'
}

strict_shell_again() {
    set -u
    shopt -s inherit_errexit
    IFS=$'\n\t'
}

#############################################
#   Log and Checks
#############################################

exec > >(add_timestamps | tee -a "$BUILD_LOG_FILE") 2>&1
log_writer_pid=$!
log "INFO" "=== start: $DEVICE on $LINEAGE_BRANCH, WITH_GMS=$WITH_GMS, IS_DEBUG_MODE=$IS_DEBUG_MODE, SIGN_BUILDS=$SIGN_BUILDS ==="

rm -f "$PIN_WARNINGS_FILE" "$SYNC_WARNINGS_FILE" "$STEP_FAILURE_FILE"
trap finish_log EXIT
# 'docker stop' sends TERM, Ctrl-C in a shell sends INT: exit, so finish_log runs.
trap 'exit 143' TERM
trap 'exit 130' INT

log_step "checks"
"$BUILD_DIRECTORY/pins.sh" check
"$BUILD_DIRECTORY/patches.sh" merge
[[ "$IS_DEBUG_MODE" == false ]] || "$BUILD_DIRECTORY/adb_keys.sh" check
"$BUILD_DIRECTORY/signing_keys.sh" check

cd "$SOURCE_DIRECTORY"

#############################################
#   Sources
#############################################

log_step "git identity"
git config --global user.name  >/dev/null 2>&1 || git config --global user.name  "$GIT_USER_NAME"
git config --global user.email >/dev/null 2>&1 || git config --global user.email "$GIT_USER_EMAIL"
git lfs install

log_step "repo init ($LINEAGE_BRANCH)"
if [[ ! -d .repo ]]; then
    # Unbuffered, repo's messages reach the log in the order it printed them (see sync_sources.sh).
    PYTHONUNBUFFERED=1 repo init -u "$LINEAGE_MANIFEST_URL" -b "$LINEAGE_BRANCH" --git-lfs --no-clone-bundle
else
    log "INFO" ".repo already exists, skipping init."
fi

log_step "local manifests (device configs, WITH_GMS=$WITH_GMS)"
"$BUILD_DIRECTORY/local_manifests.sh"

log_step "undo local patches before sync"
"$BUILD_DIRECTORY/patches.sh" undo

log_step "repo sync"
"$BUILD_DIRECTORY/sync_sources.sh"

log_step "ccache"
ccache -M "$CCACHE_SIZE"
# Resets the statistics, so those printed at the end of the build are this build's only.
ccache -z

#############################################
#   Device Trees, Pins and Patches
#############################################

log_step "breakfast $DEVICE"
if [[ "$WITH_GMS" == true ]]; then
    # vendor/partner_gms/vendorsetup.sh (run by envsetup.sh) downloads the microG and F-Droid
    # APKs and checks their signatures with apksigner, which needs Java. The image has no Java,
    # so use the JDK shipped in the Android source tree (newest one found).
    jdk_bin_directory="$(ls -d prebuilts/jdk/jdk*/linux-x86/bin 2>/dev/null | sort -V | tail -n1 || true)"
    [[ -n "$jdk_bin_directory" && -x "$jdk_bin_directory/java" ]] || error_exit "No JDK found in prebuilts/jdk/: needed to verify the microG APKs."
    export PATH="$PWD/$jdk_bin_directory:$PATH"
    log "INFO" "Using $jdk_bin_directory/java for the microG APK checks."
fi

relax_shell_for_android_tools
# shellcheck disable=SC1091
source build/envsetup.sh
if ! breakfast "$DEVICE"; then
    strict_shell_again
    # The device tree is fetched by the first breakfast run; the vendor blobs are NOT part of it.
    device_directory="$(device_tree_directory)"
    if [[ -n "$device_directory" && ! -d "vendor/${device_directory#device/}" ]]; then
        error_exit "breakfast failed: the vendor blobs are missing (vendor/${device_directory#device/}, and probably the common vendor tree too). Add their projects to a local manifest of the device configs (manifests/$WORK_DIR_NAME/), or run $device_directory/extract-files.py, then re-run."
    fi
    error_exit "breakfast $DEVICE failed. See the errors above (check $device_directory/lineage.dependencies for missing repos)."
fi
strict_shell_again

log_step "pin projects"
"$BUILD_DIRECTORY/pins.sh" apply

if [[ "$IS_DEBUG_MODE" == true ]]; then
    log_step "debug mode: trusted adb keys"
    "$BUILD_DIRECTORY/adb_keys.sh" install
fi

log_step "apply local patches (IS_DEBUG_MODE=$IS_DEBUG_MODE)"
"$BUILD_DIRECTORY/patches.sh" apply

log_step "signing keys (SIGN_BUILDS=$SIGN_BUILDS)"
"$BUILD_DIRECTORY/signing_keys.sh" install

#############################################
#   Build
#############################################

# The build system cleans the files it installed in out/ by itself only when the product or the
# build type changes, not WITH_GMS, IS_DEBUG_MODE nor SIGN_BUILDS: without this, microG's apps could
# stay in a plain build, the debug adb keys in a release build, or files signed with the other keys. The record holds the settings of the last
# build; without it (first build of an existing tree), the files are cleaned once to be sure.
log_step "variant (WITH_GMS=$WITH_GMS, IS_DEBUG_MODE=$IS_DEBUG_MODE, SIGN_BUILDS=$SIGN_BUILDS)"
build_variant="WITH_GMS=$WITH_GMS IS_DEBUG_MODE=$IS_DEBUG_MODE SIGN_BUILDS=$SIGN_BUILDS"
previous_build_variant="$(cat "$BUILD_VARIANT_FILE" 2>/dev/null || true)"
relax_shell_for_android_tools
if [[ -d "out/target/product/$DEVICE" && "$previous_build_variant" != "$build_variant" ]]; then
    log "INFO" "The last build was '${previous_build_variant:-unknown}': removing the files it installed (m installclean), so none of them ends in this one."
    m installclean || error_exit "m installclean failed, see the log above."
else
    log "INFO" "Same settings as the last build: nothing to clean."
fi
echo "$build_variant" > "$BUILD_VARIANT_FILE"

log_step "build (brunch $DEVICE)"
brunch "$DEVICE" || error_exit "build failed, see the log above."
strict_shell_again

echo
log "SUCCESS" "=== done ==="
ls -lh "out/target/product/$DEVICE/"*.zip 2>/dev/null || log "WARNING" "No zip found in out/target/product/$DEVICE/"

log_step "signature"
"$BUILD_DIRECTORY/signing_keys.sh" verify

log_step "ccache statistics of this build"
ccache -s || log "WARNING" "The ccache statistics could not be read (the build itself succeeded)."

log_step "snapshot"
"$BUILD_DIRECTORY/write_snapshot.sh" || log "WARNING" "The snapshot could not be written (the build itself succeeded)."

log_step "release files"
"$BUILD_DIRECTORY/prepare_release.sh" || log "WARNING" "The release folder could not be prepared (the build itself succeeded)."
