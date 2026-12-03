#!/usr/bin/env bash

# Prepares the files of the release of the last build, in a folder of their own, ready to attach to
# a GitHub release: $RELEASES_DIRECTORY/<release name>-<HHMM>/, holding
#   <release name>.zip              the package, named for its variant (-microg for microG)
#   <release name>.zip.sha256sum    its checksum, written for that name ('sha256sum -c' works)
#   recovery.img                    the recovery to install it with
#   <release name>.pins             the snapshot of the build (write_snapshot.sh)
# The time is in the name of the folder only, so several builds of a day keep their own folder.
# The files are copies, not hard links: the next build rewrites its package and its recovery in
# place, which would change every hard link to them. A debug build gets no folder: it trusts an adb
# key, and must never be published.
#
# Run by build_lineage.sh after the snapshot of a successful build.

#############################################
#   Init Script
#############################################

SCRIPT_PATH=$(realpath "$0")
SCRIPT_DIRECTORY=$(dirname "$SCRIPT_PATH")

# shellcheck source=../utils/init_script.sh
source "$SCRIPT_DIRECTORY/../utils/init_script.sh"
# shellcheck source=work_paths.sh
source "$BUILD_DIRECTORY/work_paths.sh"

require DEVICE
require_boolean WITH_GMS IS_DEBUG_MODE SIGN_BUILDS

#############################################
#   Prepare the Release Folder
#############################################

if [[ "$IS_DEBUG_MODE" == true ]]; then
    log "INFO" "Debug build: no release folder, since a debug build trusts your adb key and must never be published."
    exit 0
fi

release="$(release_name)"
[[ -n "$release" ]] || error_exit "No package in $SOURCE_DIRECTORY/out/target/product/$DEVICE: nothing to release."
package="$(newest_package)"
recovery="$SOURCE_DIRECTORY/out/target/product/$DEVICE/recovery.img"
snapshot="$SNAPSHOTS_DIRECTORY/$release.pins"
release_directory="$RELEASES_DIRECTORY/$release-$(date +%H%M)"

mkdir -p "$release_directory"
# --reflink=auto shares the data on filesystems that can (btrfs, xfs), and copies it elsewhere.
cp --reflink=auto "$package" "$release_directory/$release.zip"
(cd "$release_directory" && sha256sum "$release.zip" > "$release.zip.sha256sum")
if [[ -f "$recovery" ]]; then
    cp --reflink=auto "$recovery" "$release_directory/recovery.img"
else
    log "WARNING" "No $recovery: the release folder has no recovery."
fi
if [[ -f "$snapshot" ]]; then
    cp "$snapshot" "$release_directory/"
else
    log "WARNING" "No snapshot $snapshot: the release folder has no .pins."
fi
log "SUCCESS" "Release files ready in $release_directory"
[[ "$SIGN_BUILDS" == true ]] \
    || log "INFO" "Not signed (SIGN_BUILDS=false): these files use the public test keys, so anyone can make an update its recovery installs without a warning. Fine for your own phone; sign the builds you publish."
