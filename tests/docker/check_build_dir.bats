#!/usr/bin/env bats

# Tests of scripts/docker/check_build_dir.sh. The build folder is a temporary folder: the commands
# that look at a real mount and filesystem are stubs, which answer with the values of FAKE_* variables.
#   mountpoint  succeeds unless FAKE_NOT_MOUNTED is set
#   stat -f     prints FAKE_FILESYSTEM (other uses of stat run the real one)
#   df          prints FAKE_FREE_BYTES, or FAKE_USED_BYTES with --output=used
#   findmnt     prints FAKE_MOUNT_ROOT, where the mount starts in the filesystem
#   du          prints FAKE_BUILD_BYTES, and records that it ran

load '../test_helper'

GIGABYTE=1000000000

setup() {
    setup_stubs
    stub_command mountpoint '[[ -z "${FAKE_NOT_MOUNTED:-}" ]]'
    stub_command stat 'if [[ "$1" == -f ]]; then echo "$FAKE_FILESYSTEM"; else exec /usr/bin/stat "$@"; fi'
    stub_command df 'if [[ " $* " == *" --output=used "* ]]; then printf "Used\n%s\n" "$FAKE_USED_BYTES"; else printf "Avail\n%s\n" "$FAKE_FREE_BYTES"; fi'
    stub_command findmnt 'echo "$FAKE_MOUNT_ROOT"'
    stub_command du 'touch "$BATS_TEST_TMPDIR/du-ran"; printf "%s\t%s\n" "$FAKE_BUILD_BYTES" "${@: -1}"'
    export BUILD_MOUNT="$BATS_TEST_TMPDIR/build"
    export WORK_DIR_NAME='lineage-23.2'
    export REQUIRED_BUILD_BYTES=$((350 * GIGABYTE))
    export FAKE_FILESYSTEM='ext2/ext3' FAKE_MOUNT_ROOT='/'
    mkdir -p "$BUILD_MOUNT"
}

@test "Should start at once when the free space alone holds a complete build" {
    export FAKE_FREE_BYTES=$((400 * GIGABYTE))

    run "$SCRIPTS_DIRECTORY/docker/check_build_dir.sh"

    [ "$status" -eq 0 ]
    [[ "$output" == *"[SUCCESS] $BUILD_MOUNT (ext2/ext3), 400 GB free (>= 350 GB for a complete build)."* ]]
    [ ! -e "$BATS_TEST_TMPDIR/du-ran" ]
}

@test "Should refuse a build folder too small for a new build" {
    export FAKE_FREE_BYTES=$((100 * GIGABYTE))

    run "$SCRIPTS_DIRECTORY/docker/check_build_dir.sh"

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] Only 100 GB free in the build folder, and no build to reuse in $BUILD_MOUNT/lineage-23.2: a complete build needs 350 GB."* ]]
}

@test "Should count the used space of a whole filesystem that holds only the build, without measuring it" {
    mkdir -p "$BUILD_MOUNT/lineage-23.2" "$BUILD_MOUNT/lost+found"
    export FAKE_FREE_BYTES=$((100 * GIGABYTE)) FAKE_USED_BYTES=$((260 * GIGABYTE))

    run "$SCRIPTS_DIRECTORY/docker/check_build_dir.sh"

    [ "$status" -eq 0 ]
    [[ "$output" == *"[SUCCESS] $BUILD_MOUNT (ext2/ext3), 100 GB free + 260 GB used by the build of lineage-23.2 (>= 350 GB for a complete build)."* ]]
    [ ! -e "$BATS_TEST_TMPDIR/du-ran" ]
}

@test "Should measure the build when the build folder is a subfolder, holds something else, or is btrfs" {
    mkdir -p "$BUILD_MOUNT/lineage-23.2"
    export FAKE_FREE_BYTES=$((100 * GIGABYTE)) FAKE_USED_BYTES=$((900 * GIGABYTE)) FAKE_BUILD_BYTES=$((260 * GIGABYTE))

    FAKE_MOUNT_ROOT='/builds' run "$SCRIPTS_DIRECTORY/docker/check_build_dir.sh"
    [ "$status" -eq 0 ]
    [[ "$output" == *"100 GB free + 260 GB used by the build of lineage-23.2"* ]]
    [ -e "$BATS_TEST_TMPDIR/du-ran" ]

    mkdir "$BUILD_MOUNT/lineage-22.2"
    run "$SCRIPTS_DIRECTORY/docker/check_build_dir.sh"
    [[ "$output" == *"100 GB free + 260 GB used by the build of lineage-23.2"* ]]

    rmdir "$BUILD_MOUNT/lineage-22.2"
    FAKE_FILESYSTEM='btrfs' run "$SCRIPTS_DIRECTORY/docker/check_build_dir.sh"
    [[ "$output" == *"100 GB free + 260 GB used by the build of lineage-23.2"* ]]
}

@test "Should refuse a build that still lacks room, rounding the missing space up" {
    mkdir -p "$BUILD_MOUNT/lineage-23.2"
    export FAKE_FREE_BYTES=$((50 * GIGABYTE)) FAKE_USED_BYTES=$((200 * GIGABYTE + 1))

    run "$SCRIPTS_DIRECTORY/docker/check_build_dir.sh"

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] Only 50 GB free in the build folder, + 200 GB used by the build of lineage-23.2: a complete build needs 350 GB, 100 GB more."* ]]
}

@test "Should refuse a build folder that is not mounted" {
    export FAKE_NOT_MOUNTED=1

    run "$SCRIPTS_DIRECTORY/docker/check_build_dir.sh"

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] $BUILD_MOUNT is not a mount point"* ]]
}

@test "Should refuse a filesystem that is not a Linux one" {
    export FAKE_FILESYSTEM='exfat'

    run "$SCRIPTS_DIRECTORY/docker/check_build_dir.sh"

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] The filesystem of the build folder is 'exfat'. A Linux filesystem (ext4 recommended) is required."* ]]
}
