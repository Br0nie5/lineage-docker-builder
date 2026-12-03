#!/usr/bin/env bash

# === WORK_PATHS (source only) ===
#
# Paths of the build of one LineageOS version, in its folder of the build folder. Sourced after
# init_script.sh, once BUILD_MOUNT and WORK_DIR_NAME are set:
#
#   source "$BUILD_DIRECTORY/work_paths.sh"

# The paths are used by the scripts that source this file.
# shellcheck disable=SC2034

require BUILD_MOUNT WORK_DIR_NAME

#############################################
#   Paths in the Build Folder
#############################################

# The folder of this version in the build folder: everything below lives in it.
WORK_DIRECTORY="$BUILD_MOUNT/$WORK_DIR_NAME"
# The Android source tree, and the build output in out/.
SOURCE_DIRECTORY="$WORK_DIRECTORY/src"
# The log of every run, with timestamps.
BUILD_LOG_FILE="$WORK_DIRECTORY/build.log"
# The patches of the current run: the device configs' and the user's, merged.
MERGED_PATCHES_DIRECTORY="$WORK_DIRECTORY/patches"
# A copy of every patch applied to the source tree, to undo it on the next run even when its file
# is gone from the device configs or from the user's folder.
APPLIED_PATCHES_DIRECTORY="$WORK_DIRECTORY/applied-patches"
# The files copied into the source tree besides the patches (one path per line), removed with them.
EXTRA_FILES_RECORD_FILE="$APPLIED_PATCHES_DIRECTORY/extra-files"
# The names of the local manifests copied into the source tree by the last run (one per line),
# removed on the next one, so a manifest gone from the device configs leaves the source tree too.
COPIED_MANIFESTS_RECORD_FILE="$WORK_DIRECTORY/copied-manifests"
# The pins behind the tip of their branch, repeated at the end of the log.
PIN_WARNINGS_FILE="$WORK_DIRECTORY/tmp/pin-warnings"
# The warning of a sync that only succeeded when retried with one job, repeated at the end of the log.
SYNC_WARNINGS_FILE="$WORK_DIRECTORY/tmp/sync-warnings"
# The output of the last repo sync, read to find the projects that failed.
SYNC_OUTPUT_FILE="$WORK_DIRECTORY/tmp/sync-output"
# Why the step that stopped the build failed, written by a step that could tell: the reason on the
# first line, what to do on the second (optional). The verdict at the end of the log repeats them.
STEP_FAILURE_FILE="$WORK_DIRECTORY/tmp/step-failure"
# The .pins snapshots written after each successful build.
SNAPSHOTS_DIRECTORY="$WORK_DIRECTORY/snapshots"
# The settings of the last build that installed files in out/ (WITH_GMS, IS_DEBUG_MODE), to clean
# them when the next build has other settings.
BUILD_VARIANT_FILE="$WORK_DIRECTORY/build-variant"
# A folder per successful release build, with the files to attach to its release.
RELEASES_DIRECTORY="$WORK_DIRECTORY/releases"

#############################################
#   Print the path of the device tree in the source tree (device/<vendor>/$DEVICE), or nothing
#   before breakfast has fetched it
# Usage: device_tree_directory
#############################################

device_tree_directory() {
    require DEVICE
    (cd "$SOURCE_DIRECTORY" && ls -d device/*/"$DEVICE" 2>/dev/null | head -n1) || true
}

#############################################
#   Print the path of the newest LineageOS package of the device in out/ (the last build's), or
#   nothing before a build has made one
# Usage: newest_package
#############################################

newest_package() {
    require DEVICE
    ls -t "$SOURCE_DIRECTORY/out/target/product/$DEVICE/"lineage-*.zip 2>/dev/null | head -n1 || true
}

#############################################
#   Print the name of the release of the last build: the name of its package without .zip, with
#   -microg for a microG build (the build names both variants the same), or nothing without a package
# Usage: release_name
#
#   release_name    # lineage-23.2-20261201-UNOFFICIAL-<device>-microg
#############################################

release_name() {
    local package name
    require_boolean WITH_GMS
    package="$(newest_package)"
    [[ -n "$package" ]] || return 0
    name="$(basename "$package" .zip)"
    [[ "$WITH_GMS" == false ]] || name="$name-microg"
    echo "$name"
}
