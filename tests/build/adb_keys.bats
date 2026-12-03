#!/usr/bin/env bats

# Tests of scripts/build/adb_keys.sh: checking the adb public keys of a debug build, and copying
# them into the device tree, where 'patches.sh undo' removes them.

load '../test_helper'

setup() {
    export BUILD_MOUNT="$BATS_TEST_TMPDIR/build"
    export WORK_DIR_NAME='lineage-23.2'
    export DEVICE='phone'
    export ADB_KEYS_FILE="$BATS_TEST_TMPDIR/adb_keys"
    DEVICE_TREE="$BUILD_MOUNT/lineage-23.2/src/device/acme/phone"
    mkdir -p "$DEVICE_TREE"
}

#############################################
#   Print an invented adb public key: about 700 base64 characters, then a name
# Usage: invented_adb_public_key <name>
#############################################

invented_adb_public_key() {
    printf '%0700d' 0 | tr '0' 'A'
    echo "= $1"
}

@test "Should accept a file of adb public keys, one per line, and copy it into the device tree" {
    { invented_adb_public_key laptop; echo; invented_adb_public_key desktop; } > "$ADB_KEYS_FILE"

    run "$SCRIPTS_DIRECTORY/build/adb_keys.sh" check
    [ "$status" -eq 0 ]
    [[ "$output" == *"[SUCCESS] Debug mode: 2 adb key(s) from $ADB_KEYS_FILE will be trusted by this build."* ]]

    run "$SCRIPTS_DIRECTORY/build/adb_keys.sh" install
    [ "$status" -eq 0 ]
    cmp "$ADB_KEYS_FILE" "$DEVICE_TREE/adb_keys"
    [ "$(cat "$BUILD_MOUNT/lineage-23.2/applied-patches/extra-files")" = "$DEVICE_TREE/adb_keys" ]
}

@test "Should refuse a private key" {
    printf -- '-----BEGIN PRIVATE KEY-----\nMIIEvQIBADANBg\n-----END PRIVATE KEY-----\n' > "$ADB_KEYS_FILE"

    run "$SCRIPTS_DIRECTORY/build/adb_keys.sh" check

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] $ADB_KEYS_FILE contains a PRIVATE key. Use adbkey.pub only."* ]]
}

@test "Should refuse a line that is not an adb public key" {
    { invented_adb_public_key laptop; echo 'ssh-ed25519 AAAAC3Nza tester@example.com'; } > "$ADB_KEYS_FILE"

    run "$SCRIPTS_DIRECTORY/build/adb_keys.sh" check

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] $ADB_KEYS_FILE line 2 does not look like an adb public key"* ]]
}

@test "Should refuse a missing key file, saying where to mount it" {
    run "$SCRIPTS_DIRECTORY/build/adb_keys.sh" check

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] IS_DEBUG_MODE=true but $ADB_KEYS_FILE does not exist. Mount your adb public key there"* ]]
}
