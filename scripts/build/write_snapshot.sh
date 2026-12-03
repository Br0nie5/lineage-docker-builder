#!/usr/bin/env bash

# Writes a snapshot of the source tree to $SNAPSHOTS_DIRECTORY: the exact commit of every project,
# in the .pins format, after a successful build, below comments saying which device configs and
# local patches the build used. To rebuild this state later, use the same device configs, and copy
# the lines you need into <custom>/pins/lineage-<version>.pins.
# The snapshot is named after the package of the build, with -microg for a microG build:
# lineage-23.2-20261201-UNOFFICIAL-<device>-microg.pins, ready to attach to its release. A later
# build of the same day and variant replaces it, as it replaces its package.
# (Not 'repo manifest -r': it records the branch tips that repo synced, not the pinned commits.)

#############################################
#   Init Script
#############################################

SCRIPT_PATH=$(realpath "$0")
SCRIPT_DIRECTORY=$(dirname "$SCRIPT_PATH")

# shellcheck source=../utils/init_script.sh
source "$SCRIPT_DIRECTORY/../utils/init_script.sh"
# shellcheck source=work_paths.sh
source "$BUILD_DIRECTORY/work_paths.sh"

require DEVICE SYNC_JOBS DEVICE_CONFIGS_DIR
require_boolean WITH_GMS IS_DEBUG_MODE SIGN_BUILDS

#############################################
#   Print the name of the snapshot, without its extension: the name of the release of this build;
#   without a package, the name of the version and the current date and time
# Usage: snapshot_name
#############################################

snapshot_name() {
    local name
    name="$(release_name)"
    [[ -n "$name" ]] || name="$WORK_DIR_NAME-$(date +%Y%m%d-%H%M)"
    echo "$name"
}

#############################################
#   Print a comment saying which device configs the build used: the repository, the reference and
#   the commit of a clone; the commit of a mounted folder, and whether it had uncommitted changes
# Usage: describe_device_configs
#############################################

describe_device_configs() {
    local commit changes=""
    # The clone belongs to root, and a mounted folder to whoever owns it on the host: git refuses a
    # repository of another user unless it is declared safe.
    commit="$(git -c safe.directory="$DEVICE_CONFIGS_DIR" -C "$DEVICE_CONFIGS_DIR" rev-parse HEAD 2>/dev/null || true)"
    if [[ -n "${DEVICE_CONFIGS_URL:-}" ]]; then
        echo "# Device configs: $DEVICE_CONFIGS_URL at ${DEVICE_CONFIGS_REF:-its default branch}, commit $commit."
    elif [[ -z "$commit" ]]; then
        echo "# Device configs: the folder mounted on $DEVICE_CONFIGS_DIR, not a git repository."
    else
        [[ -z "$(git -c safe.directory="$DEVICE_CONFIGS_DIR" -C "$DEVICE_CONFIGS_DIR" status --porcelain)" ]] || changes=", with uncommitted changes"
        echo "# Device configs: the folder mounted on $DEVICE_CONFIGS_DIR, commit $commit$changes."
    fi
}

#############################################
#   Print a comment saying which keys signed the build
# Usage: describe_signature
#############################################

describe_signature() {
    if [[ "$SIGN_BUILDS" == true ]]; then
        echo "# Signed with the keys of certificate SHA-256 $("$BUILD_DIRECTORY/signing_keys.sh" fingerprint)."
    else
        echo "# Signed with the public test keys of AOSP (SIGN_BUILDS=false)."
    fi
}

#############################################
#   Write the Snapshot
#############################################

snapshot_file="$SNAPSHOTS_DIRECTORY/$(snapshot_name).pins"
cd "$SOURCE_DIRECTORY"
mkdir -p "$SNAPSHOTS_DIRECTORY"
{
    echo "# Snapshot of $WORK_DIR_NAME after the build of $(date '+%F %T') ($DEVICE, WITH_GMS=$WITH_GMS, IS_DEBUG_MODE=$IS_DEBUG_MODE)."
    describe_device_configs
    describe_signature
    echo "# Commits only: the local patches below were applied on top of them (uncommitted)."
    find "$APPLIED_PATCHES_DIRECTORY" -type f -name '*.patch' 2>/dev/null | sed "s|^$APPLIED_PATCHES_DIRECTORY/|#   patch: |" | sort || true
    repo forall -j"$SYNC_JOBS" -c 'printf "%-60s %s\n" "$REPO_PATH" "$(git rev-parse HEAD)"' | sort
} > "$snapshot_file.tmp"
mv "$snapshot_file.tmp" "$snapshot_file"
log "SUCCESS" "Snapshot of $(grep -vc '^#' "$snapshot_file") projects saved: $snapshot_file"
