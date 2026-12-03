#!/usr/bin/env bats

# Tests of scripts/build/patches.sh: merging the device configs' patches with the user's, applying them to
# a git project of the source tree, and undoing them before the next sync.

load '../test_helper'

PROJECT='device/acme/phone'

setup() {
    export BUILD_MOUNT="$BATS_TEST_TMPDIR/build"
    export WORK_DIR_NAME='lineage-23.2'
    export DEVICE_CONFIGS_DIR="$BATS_TEST_TMPDIR/device-configs"
    export CUSTOM_DIR="$BATS_TEST_TMPDIR/custom"
    export IS_DEBUG_MODE=false
    DEVICE_PATCHES="$DEVICE_CONFIGS_DIR/patches/lineage-23.2/$PROJECT"
    CUSTOM_PATCHES="$CUSTOM_DIR/patches/lineage-23.2/$PROJECT"
    SOURCE_PROJECT="$BUILD_MOUNT/lineage-23.2/src/$PROJECT"
    MERGED_PATCHES="$BUILD_MOUNT/lineage-23.2/patches/$PROJECT"
    create_git_project "$SOURCE_PROJECT"
}

@test "Should merge the user's patches over the device configs': added, replaced, or disabled by an empty file" {
    write_new_file_patch "$DEVICE_PATCHES/0001-kept.patch" kept
    write_new_file_patch "$DEVICE_PATCHES/0002-replaced.patch" device
    write_new_file_patch "$DEVICE_PATCHES/0003-disabled.patch" disabled
    write_new_file_patch "$CUSTOM_PATCHES/0002-replaced.patch" user
    : > "$CUSTOM_PATCHES/0003-disabled.patch"
    write_new_file_patch "$CUSTOM_PATCHES/0004-added.patch" added

    run "$SCRIPTS_DIRECTORY/build/patches.sh" merge

    [ "$status" -eq 0 ]
    [[ "$output" == *"Disabled by $CUSTOM_DIR/patches/lineage-23.2: $PROJECT/0003-disabled.patch"* ]]
    [ "$(cd "$MERGED_PATCHES" && ls)" = "$(printf '0001-kept.patch\n0002-replaced.patch\n0004-added.patch')" ]
    grep -q '^+user$' "$MERGED_PATCHES/0002-replaced.patch"
}

@test "Should warn about an empty patch that disables no patch of the device configs" {
    mkdir -p "$CUSTOM_PATCHES"
    : > "$CUSTOM_PATCHES/0009-misspelled.patch"

    run "$SCRIPTS_DIRECTORY/build/patches.sh" merge

    [ "$status" -eq 0 ]
    [[ "$output" == *"[WARNING] $CUSTOM_PATCHES/0009-misspelled.patch is empty but the device configs have no such patch to disable"* ]]
}

@test "Should apply no patch when neither the device configs nor the user have a patch folder" {
    run "$SCRIPTS_DIRECTORY/build/patches.sh" merge
    [ "$status" -eq 0 ]
    [[ "$output" == *"Patches: 0 from $DEVICE_CONFIGS_DIR/patches/lineage-23.2, 0 from $CUSTOM_DIR/patches/lineage-23.2, 0 to apply"* ]]

    run "$SCRIPTS_DIRECTORY/build/patches.sh" apply
    [ "$status" -eq 0 ]
    [ -z "$(git -C "$SOURCE_PROJECT" status --porcelain)" ]
}

@test "Should apply the patches, then undo them before the next sync even once their file is gone" {
    write_new_file_patch "$DEVICE_PATCHES/0001-first.patch" first
    write_new_file_patch "$DEVICE_PATCHES/0002-second.patch" second
    "$SCRIPTS_DIRECTORY/build/patches.sh" merge

    run "$SCRIPTS_DIRECTORY/build/patches.sh" apply

    [ "$status" -eq 0 ]
    [ "$(cat "$SOURCE_PROJECT/added-first.txt")" = first ]
    [ "$(cat "$SOURCE_PROJECT/added-second.txt")" = second ]

    rm "$DEVICE_PATCHES/0002-second.patch"
    "$SCRIPTS_DIRECTORY/build/patches.sh" merge
    run "$SCRIPTS_DIRECTORY/build/patches.sh" undo

    [ "$status" -eq 0 ]
    [[ "$output" == *"Undid 0002-second.patch in $PROJECT"* ]]
    [ -z "$(git -C "$SOURCE_PROJECT" status --porcelain)" ]
}

@test "Should apply the DEBUG patches in debug mode only" {
    write_new_file_patch "$DEVICE_PATCHES/0001-DEBUG-trust-keys.patch" debug
    write_new_file_patch "$DEVICE_PATCHES/0002-always.patch" always

    run "$SCRIPTS_DIRECTORY/build/patches.sh" merge
    [ "$status" -eq 0 ]
    [[ "$output" == *"Patches: 2 from $DEVICE_CONFIGS_DIR/patches/lineage-23.2, 0 from $CUSTOM_DIR/patches/lineage-23.2, 1 to apply (1 DEBUG patch(es) skipped: debug mode is off)"* ]]

    IS_DEBUG_MODE=false run "$SCRIPTS_DIRECTORY/build/patches.sh" apply
    [ "$status" -eq 0 ]
    [ ! -e "$SOURCE_PROJECT/added-debug.txt" ]
    [ "$(cat "$SOURCE_PROJECT/added-always.txt")" = always ]

    IS_DEBUG_MODE=true run "$SCRIPTS_DIRECTORY/build/patches.sh" apply
    [ "$status" -eq 0 ]
    [ "$(cat "$SOURCE_PROJECT/added-debug.txt")" = debug ]
}

@test "Should stop on a patch that no longer applies to its project" {
    mkdir -p "$DEVICE_PATCHES"
    cat > "$DEVICE_PATCHES/0001-outdated.patch" <<'EOF'
diff --git a/config.mk b/config.mk
--- a/config.mk
+++ b/config.mk
@@ -1,2 +1,2 @@
 line one
-a line upstream removed
+line changed by the patch
EOF
    "$SCRIPTS_DIRECTORY/build/patches.sh" merge

    run "$SCRIPTS_DIRECTORY/build/patches.sh" apply

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] Patch $MERGED_PATCHES/0001-outdated.patch does not apply to $PROJECT"* ]]
}

@test "Should refuse a debug mode that is neither true nor false" {
    IS_DEBUG_MODE=yes run "$SCRIPTS_DIRECTORY/build/patches.sh" apply

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] IS_DEBUG_MODE must be 'true' or 'false' (got 'yes')."* ]]
}

@test "Should refuse an unknown command" {
    run "$SCRIPTS_DIRECTORY/build/patches.sh" remove

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] Usage: patches.sh merge|undo|apply"* ]]
}
