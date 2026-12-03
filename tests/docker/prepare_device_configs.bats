#!/usr/bin/env bats

# Tests of scripts/docker/prepare_device_configs.sh: a mounted folder of device configs, or a clone
# of their repository at a reference. The repository is a local git project, REMOTE, whose path is
# its URL; `mountpoint` is a stub that says the folder is mounted when FAKE_MOUNTED is set.

load '../test_helper'

setup() {
    setup_stubs
    stub_command mountpoint '[[ -n "${FAKE_MOUNTED:-}" ]]'
    export DEVICE_CONFIGS_DIR="$BATS_TEST_TMPDIR/device-configs"
    REMOTE="$BATS_TEST_TMPDIR/remote/phone-configs"
    create_git_project "$REMOTE"
    FIRST_COMMIT="$(git -C "$REMOTE" rev-parse HEAD)"
    git -C "$REMOTE" tag 1.0.0
    echo 'line three' >> "$REMOTE/config.mk"
    commit_all "$REMOTE" "Second commit"
}

@test "Should use the mounted folder as it is" {
    mkdir -p "$DEVICE_CONFIGS_DIR"

    FAKE_MOUNTED=1 run "$SCRIPTS_DIRECTORY/docker/prepare_device_configs.sh"

    [ "$status" -eq 0 ]
    [[ "$output" == *"[INFO] Device configs: the folder mounted on $DEVICE_CONFIGS_DIR."* ]]
    [ -z "$(ls -A "$DEVICE_CONFIGS_DIR")" ]
}

@test "Should refuse device configs both mounted and set by a URL" {
    FAKE_MOUNTED=1 DEVICE_CONFIGS_URL="$REMOTE" run "$SCRIPTS_DIRECTORY/docker/prepare_device_configs.sh"

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] Device configs are both mounted on $DEVICE_CONFIGS_DIR and set by DEVICE_CONFIGS_URL ($REMOTE): keep one of the two."* ]]
}

@test "Should refuse to start without device configs" {
    run "$SCRIPTS_DIRECTORY/docker/prepare_device_configs.sh"

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] No device configs: mount their folder on $DEVICE_CONFIGS_DIR, or set DEVICE_CONFIGS_URL"* ]]
}

@test "Should clone the default branch without a reference, then fetch it again on the next start" {
    export DEVICE_CONFIGS_URL="$REMOTE"

    run "$SCRIPTS_DIRECTORY/docker/prepare_device_configs.sh"
    [ "$status" -eq 0 ]
    [ "$(cat "$DEVICE_CONFIGS_DIR/config.mk")" = "$(printf 'line one\nline two\nline three')" ]

    echo 'line four' >> "$REMOTE/config.mk"
    commit_all "$REMOTE" "Third commit"
    echo 'a leftover' > "$DEVICE_CONFIGS_DIR/leftover.txt"
    run "$SCRIPTS_DIRECTORY/docker/prepare_device_configs.sh"

    [ "$status" -eq 0 ]
    [[ "$output" == *"[SUCCESS] Device configs: $REMOTE at its default branch ($(git -C "$REMOTE" rev-parse --short HEAD))."* ]]
    [ "$(tail -n1 "$DEVICE_CONFIGS_DIR/config.mk")" = 'line four' ]
    [ ! -e "$DEVICE_CONFIGS_DIR/leftover.txt" ]
}

@test "Should check out the tag, the branch or the commit given as the reference" {
    export DEVICE_CONFIGS_URL="$REMOTE"
    git -C "$REMOTE" branch experiment "$FIRST_COMMIT"

    for reference in 1.0.0 experiment "${FIRST_COMMIT:0:12}"; do
        DEVICE_CONFIGS_REF="$reference" run "$SCRIPTS_DIRECTORY/docker/prepare_device_configs.sh"

        [ "$status" -eq 0 ]
        [ "$(git -C "$DEVICE_CONFIGS_DIR" rev-parse HEAD)" = "$FIRST_COMMIT" ]
    done
}

@test "Should refuse a reference that is no tag, branch or commit of the repository" {
    DEVICE_CONFIGS_URL="$REMOTE" DEVICE_CONFIGS_REF='2.0.0' run "$SCRIPTS_DIRECTORY/docker/prepare_device_configs.sh"

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] DEVICE_CONFIGS_REF=2.0.0 is no tag, branch or commit of $REMOTE."* ]]
}
