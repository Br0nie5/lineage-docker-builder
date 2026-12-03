#!/usr/bin/env bats

# Tests of scripts/build/write_snapshot.sh: the snapshot of the commits of the source tree, named
# after the package of the build, with the device configs it used. `repo` is a stub that lists two
# projects and their commits, and `date` a stub fixed to the end of a build, BUILD_END. The device
# configs are a git project.

load '../test_helper'

BUILD_END_DAY='20261201-2139'
BUILD_END_TIME='2026-12-01 21:39:54'

setup() {
    setup_stubs
    stub_command repo 'printf "%-60s %s\n" device/acme/phone 1111111111111111111111111111111111111111 kernel/acme/chipset 2222222222222222222222222222222222222222'
    stub_command date "if [[ \"\${1:-}\" == '+%Y%m%d-%H%M' ]]; then echo '$BUILD_END_DAY'; else echo '$BUILD_END_TIME'; fi"
    export BUILD_MOUNT="$BATS_TEST_TMPDIR/build"
    export WORK_DIR_NAME='lineage-23.2'
    export DEVICE='phone'
    export SYNC_JOBS=4
    export WITH_GMS=false IS_DEBUG_MODE=false SIGN_BUILDS=false
    export DEVICE_CONFIGS_DIR="$BATS_TEST_TMPDIR/device-configs"
    create_git_project "$DEVICE_CONFIGS_DIR"
    DEVICE_CONFIGS_COMMIT="$(git -C "$DEVICE_CONFIGS_DIR" rev-parse HEAD)"
    PRODUCT_DIRECTORY="$BUILD_MOUNT/lineage-23.2/src/out/target/product/phone"
    SNAPSHOTS="$BUILD_MOUNT/lineage-23.2/snapshots"
    mkdir -p "$PRODUCT_DIRECTORY"
}

@test "Should name the snapshot after the newest package of the device, and list every project" {
    touch -d '2026-11-27 09:00' "$PRODUCT_DIRECTORY/lineage-23.2-20261127-UNOFFICIAL-phone.zip"
    touch -d '2026-12-01 21:37' "$PRODUCT_DIRECTORY/lineage-23.2-20261201-UNOFFICIAL-phone.zip"
    touch "$PRODUCT_DIRECTORY/lineage_phone-ota.zip"

    run "$SCRIPTS_DIRECTORY/build/write_snapshot.sh"

    [ "$status" -eq 0 ]
    [[ "$output" == *"[SUCCESS] Snapshot of 2 projects saved: $SNAPSHOTS/lineage-23.2-20261201-UNOFFICIAL-phone.pins"* ]]
    grep -q '^device/acme/phone  *1111111111111111111111111111111111111111$' "$SNAPSHOTS/lineage-23.2-20261201-UNOFFICIAL-phone.pins"
    grep -q "^# Snapshot of lineage-23.2 after the build of $BUILD_END_TIME (phone, WITH_GMS=false, IS_DEBUG_MODE=false).$" "$SNAPSHOTS/lineage-23.2-20261201-UNOFFICIAL-phone.pins"
    grep -qx "# Signed with the public test keys of AOSP (SIGN_BUILDS=false)." "$SNAPSHOTS/lineage-23.2-20261201-UNOFFICIAL-phone.pins"
}

@test "Should record the mounted device configs, and whether they had uncommitted changes" {
    echo 'an experiment' >> "$DEVICE_CONFIGS_DIR/config.mk"

    run "$SCRIPTS_DIRECTORY/build/write_snapshot.sh"

    [ "$status" -eq 0 ]
    grep -qx "# Device configs: the folder mounted on $DEVICE_CONFIGS_DIR, commit $DEVICE_CONFIGS_COMMIT, with uncommitted changes." "$SNAPSHOTS/lineage-23.2-$BUILD_END_DAY.pins"
}

@test "Should record the repository, the reference and the commit of cloned device configs" {
    DEVICE_CONFIGS_URL='https://example.com/phone-configs.git' DEVICE_CONFIGS_REF='1.0.0' run "$SCRIPTS_DIRECTORY/build/write_snapshot.sh"

    [ "$status" -eq 0 ]
    grep -qx "# Device configs: https://example.com/phone-configs.git at 1.0.0, commit $DEVICE_CONFIGS_COMMIT." "$SNAPSHOTS/lineage-23.2-$BUILD_END_DAY.pins"
}

@test "Should add -microg to the name of the snapshot of a microG build, and list its applied patches" {
    touch "$PRODUCT_DIRECTORY/lineage-23.2-20261201-UNOFFICIAL-phone.zip"
    mkdir -p "$BUILD_MOUNT/lineage-23.2/applied-patches/vendor/acme/phone"
    touch "$BUILD_MOUNT/lineage-23.2/applied-patches/vendor/acme/phone/0001-fix.patch"

    WITH_GMS=true run "$SCRIPTS_DIRECTORY/build/write_snapshot.sh"

    [ "$status" -eq 0 ]
    grep -q '^#   patch: vendor/acme/phone/0001-fix.patch$' "$SNAPSHOTS/lineage-23.2-20261201-UNOFFICIAL-phone-microg.pins"
}

@test "Should name the snapshot after the version and the time when the build left no package" {
    run "$SCRIPTS_DIRECTORY/build/write_snapshot.sh"

    [ "$status" -eq 0 ]
    [ -f "$SNAPSHOTS/lineage-23.2-$BUILD_END_DAY.pins" ]
}
