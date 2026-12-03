#!/usr/bin/env bash

# Checks that the build folder can hold a complete build of the version: stops with an error unless
# it is mounted on $BUILD_MOUNT, is on a Linux filesystem, and has room for REQUIRED_BUILD_BYTES.
#
# Room rule: the free space of its filesystem, plus the space the folder of the version already uses
# (a build reuses it: sources, ccache, output), must reach REQUIRED_BUILD_BYTES, the size of a
# complete build. The folder is measured only when the free space alone is not enough (see
# measure_build_bytes).
#
# Run by entrypoint.sh before every start; can also be run from a shell in the container.

#############################################
#   Init Script
#############################################

SCRIPT_PATH=$(realpath "$0")
SCRIPT_DIRECTORY=$(dirname "$SCRIPT_PATH")

# shellcheck source=../utils/init_script.sh
source "$SCRIPT_DIRECTORY/../utils/init_script.sh"
# shellcheck source=../build/work_paths.sh
source "$BUILD_DIRECTORY/work_paths.sh"

require_number REQUIRED_BUILD_BYTES

#############################################
#   Print a number of bytes in GB
# Usage: in_gigabytes <bytes>
#############################################

in_gigabytes() {
    echo "$(( $1 / 1000000000 )) GB"
}

#############################################
#   Print the bytes the folder of the version uses in the build folder
# Usage: measure_build_bytes
#############################################

# When the build folder is a whole filesystem (its mount starts at the root of the filesystem, such
# as a dedicated drive), holds nothing but the folder of the version (and lost+found), and its
# filesystem counts only files as used (ext4, xfs; not btrfs, whose snapshots count too), the used
# space of df is the size of the folder, give or take the filesystem's own records (under 1 GB), and
# it is instant.
# Otherwise du measures the folder, which can take minutes on a hard drive.
measure_build_bytes() {
    local mount_root other_entry build_bytes
    mount_root="$(findmnt -n -o FSROOT --mountpoint "$BUILD_MOUNT" | tail -n1)"
    other_entry="$(find "$BUILD_MOUNT" -mindepth 1 -maxdepth 1 ! -name "$WORK_DIR_NAME" ! -name lost+found -print -quit)"
    if [[ "$mount_root" == / && -z "$other_entry" && "$filesystem" =~ ^(ext2/ext3|ext4|xfs)$ ]]; then
        log "INFO" "The build folder is a whole filesystem holding only the build of $WORK_DIR_NAME: its used space is the size of the build."
        df --output=used -B1 "$BUILD_MOUNT" | tail -n1 | tr -d ' '
        return 0
    fi
    log "INFO" "Measuring the build to reuse in $WORK_DIRECTORY (this can take a few minutes on a hard drive)."
    # du fails when a file vanishes or can't be read while it measures: its total is still right enough.
    build_bytes="$({ du -sx -B1 "$WORK_DIRECTORY" 2>/dev/null || true; } | cut -f1)"
    [[ "$build_bytes" =~ ^[0-9]+$ ]] || error_exit "Could not measure $WORK_DIRECTORY."
    echo "$build_bytes"
}

#############################################
#   Check the Build Folder
#############################################

mountpoint -q "$BUILD_MOUNT" || error_exit "$BUILD_MOUNT is not a mount point: mount the build folder there (-v <build folder>:$BUILD_MOUNT)."

filesystem="$(stat -f -c %T "$BUILD_MOUNT")"
case "$filesystem" in
    ext2/ext3|ext4|xfs|btrfs) ;;
    *) error_exit "The filesystem of the build folder is '$filesystem'. A Linux filesystem (ext4 recommended) is required." ;;
esac

#############################################
#   Check the Room for a Complete Build
#############################################

free_bytes="$(df --output=avail -B1 "$BUILD_MOUNT" | tail -n1 | tr -d ' ')"
free="$(in_gigabytes "$free_bytes")"
required="$(in_gigabytes "$REQUIRED_BUILD_BYTES")"

if [[ "$free_bytes" -ge "$REQUIRED_BUILD_BYTES" ]]; then
    log "SUCCESS" "$BUILD_MOUNT ($filesystem), $free free (>= $required for a complete build)."
    exit 0
fi

[[ -d "$WORK_DIRECTORY" ]] \
    || error_exit "Only $free free in the build folder, and no build to reuse in $WORK_DIRECTORY: a complete build needs $required."

log "INFO" "Only $free free in the build folder, less than the $required of a complete build: counting the build to reuse."
build_bytes="$(measure_build_bytes)"
build="$(in_gigabytes "$build_bytes")"

if [[ $((free_bytes + build_bytes)) -ge "$REQUIRED_BUILD_BYTES" ]]; then
    log "SUCCESS" "$BUILD_MOUNT ($filesystem), $free free + $build used by the build of $WORK_DIR_NAME (>= $required for a complete build)."
else
    error_exit "Only $free free in the build folder, + $build used by the build of $WORK_DIR_NAME: a complete build needs $required, $(( (REQUIRED_BUILD_BYTES - free_bytes - build_bytes + 999999999) / 1000000000 )) GB more."
fi
