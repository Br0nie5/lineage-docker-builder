#!/usr/bin/env bats

# Tests of scripts/build/prepare_release.sh: the folder of the files to attach to a release, after a
# successful build. `date` is a stub fixed to the end of a build, at RELEASE_TIME.

load '../test_helper'

RELEASE_TIME='2139'

setup() {
    setup_stubs
    stub_command date "echo '$RELEASE_TIME'"
    export BUILD_MOUNT="$BATS_TEST_TMPDIR/build"
    export WORK_DIR_NAME='lineage-23.2'
    export DEVICE='phone'
    export WITH_GMS=false IS_DEBUG_MODE=false SIGN_BUILDS=false
    PRODUCT_DIRECTORY="$BUILD_MOUNT/lineage-23.2/src/out/target/product/phone"
    SNAPSHOTS="$BUILD_MOUNT/lineage-23.2/snapshots"
    RELEASES="$BUILD_MOUNT/lineage-23.2/releases"
    mkdir -p "$PRODUCT_DIRECTORY" "$SNAPSHOTS"
    echo 'the package of the build' > "$PRODUCT_DIRECTORY/lineage-23.2-20261201-UNOFFICIAL-phone.zip"
    echo 'the recovery of the build' > "$PRODUCT_DIRECTORY/recovery.img"
}

@test "Should copy the package, its checksum, the recovery and the snapshot into a folder named with the time" {
    echo 'device/acme/phone 1111111' > "$SNAPSHOTS/lineage-23.2-20261201-UNOFFICIAL-phone.pins"

    run "$SCRIPTS_DIRECTORY/build/prepare_release.sh"

    [ "$status" -eq 0 ]
    release_directory="$RELEASES/lineage-23.2-20261201-UNOFFICIAL-phone-$RELEASE_TIME"
    [[ "$output" == *"[SUCCESS] Release files ready in $release_directory"* ]]
    [[ "$output" == *"[INFO] Not signed (SIGN_BUILDS=false)"* ]]
    [ "$(cd "$release_directory" && ls)" = "$(printf 'lineage-23.2-20261201-UNOFFICIAL-phone.pins\nlineage-23.2-20261201-UNOFFICIAL-phone.zip\nlineage-23.2-20261201-UNOFFICIAL-phone.zip.sha256sum\nrecovery.img')" ]
    (cd "$release_directory" && sha256sum -c lineage-23.2-20261201-UNOFFICIAL-phone.zip.sha256sum)
    cmp "$PRODUCT_DIRECTORY/recovery.img" "$release_directory/recovery.img"
    [ "$(stat -c %i "$PRODUCT_DIRECTORY/lineage-23.2-20261201-UNOFFICIAL-phone.zip")" != "$(stat -c %i "$release_directory/lineage-23.2-20261201-UNOFFICIAL-phone.zip")" ]
}

@test "Should name the files of a microG build with -microg, its checksum included" {
    echo 'device/acme/phone 1111111' > "$SNAPSHOTS/lineage-23.2-20261201-UNOFFICIAL-phone-microg.pins"

    WITH_GMS=true run "$SCRIPTS_DIRECTORY/build/prepare_release.sh"

    [ "$status" -eq 0 ]
    release_directory="$RELEASES/lineage-23.2-20261201-UNOFFICIAL-phone-microg-$RELEASE_TIME"
    [ -f "$release_directory/lineage-23.2-20261201-UNOFFICIAL-phone-microg.pins" ]
    [[ "$(cat "$release_directory/lineage-23.2-20261201-UNOFFICIAL-phone-microg.zip.sha256sum")" == *"  lineage-23.2-20261201-UNOFFICIAL-phone-microg.zip" ]]
    (cd "$release_directory" && sha256sum -c lineage-23.2-20261201-UNOFFICIAL-phone-microg.zip.sha256sum)
}

@test "Should prepare no release folder for a debug build" {
    IS_DEBUG_MODE=true run "$SCRIPTS_DIRECTORY/build/prepare_release.sh"

    [ "$status" -eq 0 ]
    [[ "$output" == *"[INFO] Debug build: no release folder"* ]]
    [ ! -e "$RELEASES" ]
}

@test "Should still prepare the folder without a snapshot, and say so" {
    run "$SCRIPTS_DIRECTORY/build/prepare_release.sh"

    [ "$status" -eq 0 ]
    [[ "$output" == *"[WARNING] No snapshot $SNAPSHOTS/lineage-23.2-20261201-UNOFFICIAL-phone.pins: the release folder has no .pins."* ]]
    [ -f "$RELEASES/lineage-23.2-20261201-UNOFFICIAL-phone-$RELEASE_TIME/lineage-23.2-20261201-UNOFFICIAL-phone.zip" ]
}

@test "Should refuse a build that left no package" {
    rm "$PRODUCT_DIRECTORY/lineage-23.2-20261201-UNOFFICIAL-phone.zip"

    run "$SCRIPTS_DIRECTORY/build/prepare_release.sh"

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] No package in $BUILD_MOUNT/lineage-23.2/src/out/target/product/phone: nothing to release."* ]]
}
