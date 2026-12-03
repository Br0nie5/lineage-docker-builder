#!/usr/bin/env bats

# Tests of scripts/build/local_manifests.sh: the local manifests of the device configs, with the
# user's on top, and microG's, written in the .repo/local_manifests/ folder of the source tree,
# next to the roomservice.xml that breakfast writes there.

load '../test_helper'

setup() {
    export BUILD_MOUNT="$BATS_TEST_TMPDIR/build"
    export WORK_DIR_NAME='lineage-23.2'
    export DEVICE_CONFIGS_DIR="$BATS_TEST_TMPDIR/device-configs"
    export CUSTOM_DIR="$BATS_TEST_TMPDIR/custom"
    export WITH_GMS=false
    export MICROG_REMOTE_URL='https://example.com/microg' MICROG_REPO='vendor_partner_gms' MICROG_BRANCH='main'
    DEVICE_MANIFESTS="$DEVICE_CONFIGS_DIR/manifests/lineage-23.2"
    CUSTOM_MANIFESTS="$CUSTOM_DIR/manifests/lineage-23.2"
    LOCAL_MANIFESTS="$BUILD_MOUNT/lineage-23.2/src/.repo/local_manifests"
    mkdir -p "$DEVICE_MANIFESTS" "$CUSTOM_MANIFESTS" "$LOCAL_MANIFESTS"
    echo '<manifest><!-- written by breakfast --></manifest>' > "$LOCAL_MANIFESTS/roomservice.xml"
}

#############################################
#   Write a local manifest that adds one project of the given name
# Usage: write_manifest <file> <project name>
#############################################

write_manifest() {
    echo "<manifest><project name=\"$2\" path=\"vendor/acme/$2\" remote=\"github\" /></manifest>" > "$1"
}

@test "Should copy the device configs' manifests with the user's on top: added, replaced, or disabled by an empty file" {
    write_manifest "$DEVICE_MANIFESTS/kept.xml" kept
    write_manifest "$DEVICE_MANIFESTS/replaced.xml" device
    write_manifest "$DEVICE_MANIFESTS/disabled.xml" disabled
    write_manifest "$CUSTOM_MANIFESTS/replaced.xml" user
    : > "$CUSTOM_MANIFESTS/disabled.xml"
    write_manifest "$CUSTOM_MANIFESTS/added.xml" added

    run "$SCRIPTS_DIRECTORY/build/local_manifests.sh"

    [ "$status" -eq 0 ]
    [[ "$output" == *"[INFO] Disabled by $CUSTOM_MANIFESTS: disabled.xml"* ]]
    [ "$(cd "$LOCAL_MANIFESTS" && ls)" = "$(printf 'added.xml\nkept.xml\nreplaced.xml\nroomservice.xml')" ]
    grep -q 'name="user"' "$LOCAL_MANIFESTS/replaced.xml"
}

@test "Should remove a manifest the previous run copied once it is gone from the device configs" {
    write_manifest "$DEVICE_MANIFESTS/kept.xml" kept
    write_manifest "$DEVICE_MANIFESTS/removed.xml" removed
    "$SCRIPTS_DIRECTORY/build/local_manifests.sh"

    rm "$DEVICE_MANIFESTS/removed.xml"
    run "$SCRIPTS_DIRECTORY/build/local_manifests.sh"

    [ "$status" -eq 0 ]
    [ "$(cd "$LOCAL_MANIFESTS" && ls)" = "$(printf 'kept.xml\nroomservice.xml')" ]
}

@test "Should write microG's manifest when WITH_GMS=true, and remove it when false" {
    WITH_GMS=true run "$SCRIPTS_DIRECTORY/build/local_manifests.sh"
    [ "$status" -eq 0 ]
    grep -q '<project name="vendor_partner_gms" path="vendor/partner_gms" remote="microg" revision="main" />' "$LOCAL_MANIFESTS/microg.xml"

    WITH_GMS=false run "$SCRIPTS_DIRECTORY/build/local_manifests.sh"
    [ "$status" -eq 0 ]
    [ ! -e "$LOCAL_MANIFESTS/microg.xml" ]
}

@test "Should refuse a manifest named like one the build writes itself" {
    write_manifest "$DEVICE_MANIFESTS/microg.xml" microg

    run "$SCRIPTS_DIRECTORY/build/local_manifests.sh"

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] $DEVICE_MANIFESTS/microg.xml: microg.xml is the name of a manifest the build writes itself. Rename it."* ]]
}
