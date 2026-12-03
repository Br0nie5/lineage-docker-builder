#!/usr/bin/env bats

# Tests of scripts/build/pins.sh: reading the device configs' pins and the user's, and checking out the
# pinned commits in git projects of the source tree. `repo` is a stub that gives the branch of a
# project, `origin/main`, as the manifest would.

load '../test_helper'

PROJECT='device/acme/phone'

setup() {
    setup_stubs
    stub_command repo 'echo "origin main"'
    export BUILD_MOUNT="$BATS_TEST_TMPDIR/build"
    export WORK_DIR_NAME='lineage-23.2'
    export LINEAGE_VERSION='23.2'
    export DEVICE_CONFIGS_DIR="$BATS_TEST_TMPDIR/device-configs"
    export CUSTOM_DIR="$BATS_TEST_TMPDIR/custom"
    DEVICE_PINS="$DEVICE_CONFIGS_DIR/pins"
    mkdir -p "$DEVICE_PINS" "$CUSTOM_DIR/pins" "$BUILD_MOUNT/lineage-23.2/tmp"
    SOURCE_PROJECT="$BUILD_MOUNT/lineage-23.2/src/$PROJECT"
    create_git_project "$SOURCE_PROJECT"
    FIRST_COMMIT="$(git -C "$SOURCE_PROJECT" rev-parse HEAD)"
    echo 'line three' >> "$SOURCE_PROJECT/config.mk"
    commit_all "$SOURCE_PROJECT" "Second commit"
    TIP_COMMIT="$(git -C "$SOURCE_PROJECT" rev-parse HEAD)"
    git -C "$SOURCE_PROJECT" update-ref refs/remotes/origin/main "$TIP_COMMIT"
}

@test "Should check out a pinned commit behind the tip, and record the warning repeated at the end of the log" {
    echo "$PROJECT $FIRST_COMMIT" > "$DEVICE_PINS/lineage-23.2.pins"

    run "$SCRIPTS_DIRECTORY/build/pins.sh" apply

    [ "$status" -eq 0 ]
    [ "$(git -C "$SOURCE_PROJECT" rev-parse HEAD)" = "$FIRST_COMMIT" ]
    [[ "$output" == *"[WARNING] Pinned $PROJECT at ${FIRST_COMMIT:0:7}: 1 commit(s) behind main"* ]]
    grep -q "^$PROJECT at ${FIRST_COMMIT:0:7}: 1 commit(s) behind main" "$BUILD_MOUNT/lineage-23.2/tmp/pin-warnings"
}

@test "Should let the user's pins replace the device configs', unpin with tip, and pin more projects" {
    cat > "$DEVICE_PINS/lineage-23.2.pins" <<EOF
# The device configs' pins
$PROJECT $FIRST_COMMIT
kernel/acme/chipset 1234567
EOF
    cat > "$CUSTOM_DIR/pins/lineage-23.2.pins" <<EOF
$PROJECT/ tip
hardware/acme abcdef0
vendor/acme/phone 89abcde
EOF

    run "$SCRIPTS_DIRECTORY/build/pins.sh" check

    [ "$status" -eq 0 ]
    [[ "$output" == *"[INFO] Pins: 3 project(s) pinned"* ]]
}

@test "Should leave every project at its tip when nothing is pinned" {
    echo "$PROJECT tip" > "$CUSTOM_DIR/pins/lineage-23.2.pins"
    echo "$PROJECT $FIRST_COMMIT" > "$DEVICE_PINS/lineage-23.2.pins"

    run "$SCRIPTS_DIRECTORY/build/pins.sh" apply

    [ "$status" -eq 0 ]
    [[ "$output" == *"[INFO] No pins: every project is at the tip of its branch."* ]]
    [ "$(git -C "$SOURCE_PROJECT" rev-parse HEAD)" = "$TIP_COMMIT" ]
}

@test "Should stop on a malformed line before the sync" {
    echo "$PROJECT not-a-commit" > "$CUSTOM_DIR/pins/lineage-23.2.pins"

    run "$SCRIPTS_DIRECTORY/build/pins.sh" check

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] $CUSTOM_DIR/pins/lineage-23.2.pins line 1: expected '<project path> <commit hash>' or '<project path> tip', got: $PROJECT not-a-commit"* ]]
}

@test "Should refuse a pinned commit that is not on the branch of the project" {
    git -C "$SOURCE_PROJECT" checkout -q -b experiment "$FIRST_COMMIT"
    echo 'experiment' >> "$SOURCE_PROJECT/config.mk"
    commit_all "$SOURCE_PROJECT" "Commit of another branch"
    other_branch_commit="$(git -C "$SOURCE_PROJECT" rev-parse HEAD)"
    git -C "$SOURCE_PROJECT" checkout -q "$TIP_COMMIT"
    echo "$PROJECT $other_branch_commit" > "$DEVICE_PINS/lineage-23.2.pins"

    run "$SCRIPTS_DIRECTORY/build/pins.sh" apply

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] $PROJECT: commit $other_branch_commit is not on branch main."* ]]
    [ "$(git -C "$SOURCE_PROJECT" rev-parse HEAD)" = "$TIP_COMMIT" ]
}

@test "Should refuse a pinned path that is not a project of the source tree" {
    echo "device/acme/misspelled $FIRST_COMMIT" > "$DEVICE_PINS/lineage-23.2.pins"

    run "$SCRIPTS_DIRECTORY/build/pins.sh" apply

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] $DEVICE_PINS/lineage-23.2.pins line 1: device/acme/misspelled is not a project of the source tree (typo?)."* ]]
}
