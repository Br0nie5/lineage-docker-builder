#!/usr/bin/env bats

# Tests of scripts/docker/load_settings.sh: the files of the builder, of the device configs and of
# the user, and the environment, in their order of priority. The file is sourced by a shell that
# prints the settings the tests look at.

load '../test_helper'

setup() {
    export CONFS_DIR="$BATS_TEST_TMPDIR/builder/confs"
    export DEVICE_CONFIGS_DIR="$BATS_TEST_TMPDIR/device-configs"
    export CUSTOM_DIR="$BATS_TEST_TMPDIR/custom"
    BUILDER_DEFAULTS="$CONFS_DIR/defaults.conf"
    BUILDER_VERSIONS="$CONFS_DIR/versions"
    DEVICE_DEFAULTS="$DEVICE_CONFIGS_DIR/confs/defaults.conf"
    DEVICE_VERSIONS="$DEVICE_CONFIGS_DIR/confs/versions"
    CUSTOM_VERSIONS="$CUSTOM_DIR/confs/versions"
    mkdir -p "$BUILDER_VERSIONS" "$DEVICE_VERSIONS" "$CUSTOM_VERSIONS"
    cat > "$BUILDER_DEFAULTS" <<'CONF'
# Defaults of the builder of the tests
LINEAGE_VERSION=23.2
WORK_DIR_NAME=lineage-${LINEAGE_VERSION}
LINEAGE_BRANCH=lineage-${LINEAGE_VERSION}
SYNC_JOBS=4
CONF
    echo 'DEVICE=phone' > "$DEVICE_DEFAULTS"
    echo '# The device supports 23.2 with the settings of the builder' > "$DEVICE_VERSIONS/lineage-23.2.conf"
}

#############################################
#   Source load_settings.sh in a new shell, then print the settings given as arguments
# Usage: run_load_settings <setting>...
#############################################

run_load_settings() {
    run bash -c '
        SCRIPT_PATH="$1"; shift
        source "$(dirname "$SCRIPT_PATH")/../utils/init_script.sh"
        source "$DOCKER_DIRECTORY/load_settings.sh"
        for name in "$@"; do echo "$name=${!name}"; done
    ' load_settings "$SCRIPTS_DIRECTORY/docker/load_settings.sh" "$@"
}

@test "Should take each setting from the highest layer that has it: environment, user, device configs, builder" {
    cat >> "$BUILDER_DEFAULTS" <<'CONF'
FROM_BUILDER_DEFAULTS=builder-defaults
FROM_BUILDER_VERSION=builder-defaults
FROM_DEVICE_DEFAULTS=builder-defaults
FROM_DEVICE_VERSION=builder-defaults
FROM_USER_VERSION=builder-defaults
FROM_ENVIRONMENT=builder-defaults
CONF
    printf '%s\n' FROM_BUILDER_VERSION=builder-version FROM_DEVICE_DEFAULTS=builder-version FROM_DEVICE_VERSION=builder-version FROM_USER_VERSION=builder-version > "$BUILDER_VERSIONS/lineage-23.2.conf"
    printf '%s\n' FROM_DEVICE_DEFAULTS=device-defaults FROM_DEVICE_VERSION=device-defaults FROM_USER_VERSION=device-defaults >> "$DEVICE_DEFAULTS"
    printf '%s\n' FROM_DEVICE_VERSION=device-version FROM_USER_VERSION=device-version >> "$DEVICE_VERSIONS/lineage-23.2.conf"
    echo 'FROM_USER_VERSION=user-version' > "$CUSTOM_VERSIONS/lineage-23.2.conf"

    FROM_ENVIRONMENT=environment run_load_settings FROM_BUILDER_DEFAULTS FROM_BUILDER_VERSION FROM_DEVICE_DEFAULTS FROM_DEVICE_VERSION FROM_USER_VERSION FROM_ENVIRONMENT

    [ "$status" -eq 0 ]
    [ "$output" = "$(printf '%s\n' FROM_BUILDER_DEFAULTS=builder-defaults FROM_BUILDER_VERSION=builder-version FROM_DEVICE_DEFAULTS=device-defaults FROM_DEVICE_VERSION=device-version FROM_USER_VERSION=user-version FROM_ENVIRONMENT=environment)" ]
}

@test "Should take a per-version setting from the environment, for every version" {
    WORK_DIR_NAME='lineage-shared' run_load_settings WORK_DIR_NAME LINEAGE_BRANCH

    [ "$status" -eq 0 ]
    [ "$output" = "$(printf 'WORK_DIR_NAME=lineage-shared\nLINEAGE_BRANCH=lineage-23.2')" ]
}

@test "Should take the version from the device configs' defaults before the builder's" {
    echo 'LINEAGE_VERSION=22.2' >> "$DEVICE_DEFAULTS"
    : > "$DEVICE_VERSIONS/lineage-22.2.conf"

    run_load_settings LINEAGE_VERSION WORK_DIR_NAME

    [ "$status" -eq 0 ]
    [ "$output" = "$(printf 'LINEAGE_VERSION=22.2\nWORK_DIR_NAME=lineage-22.2')" ]
}

@test "Should load a version that only the user's folder has" {
    echo 'LINEAGE_BRANCH=lineage-24.0-testing' > "$CUSTOM_VERSIONS/lineage-24.0.conf"

    LINEAGE_VERSION='24.0' run_load_settings WORK_DIR_NAME LINEAGE_BRANCH

    [ "$status" -eq 0 ]
    [ "$output" = "$(printf 'WORK_DIR_NAME=lineage-24.0\nLINEAGE_BRANCH=lineage-24.0-testing')" ]
}

@test "Should replace the references of the files once every layer is loaded, references in their values included" {
    echo 'CCACHE_SIZE=${CACHE_GIGABYTES}G' >> "$BUILDER_DEFAULTS"
    echo 'CACHE_GIGABYTES=40' >> "$DEVICE_DEFAULTS"
    echo 'RELEASE_PREFIX=${DEVICE}-${WORK_DIR_NAME}' > "$CUSTOM_VERSIONS/lineage-22.2.conf"

    LINEAGE_VERSION='22.2' DEVICE_CONFIGS_LABEL='${DEVICE}' run_load_settings CCACHE_SIZE LINEAGE_BRANCH RELEASE_PREFIX DEVICE_CONFIGS_LABEL

    [ "$status" -eq 0 ]
    [ "$output" = "$(printf '%s\n' CCACHE_SIZE=40G LINEAGE_BRANCH=lineage-22.2 RELEASE_PREFIX=phone-lineage-22.2 'DEVICE_CONFIGS_LABEL=${DEVICE}')" ]
}

@test "Should refuse a reference to a setting that is not set, or that never ends" {
    echo 'RELEASE_PREFIX=${CODENAME}-release' >> "$DEVICE_DEFAULTS"
    run_load_settings RELEASE_PREFIX
    [ "$status" -eq 1 ]
    [[ "$output" == *'[ERROR] RELEASE_PREFIX=${CODENAME}-release: the setting CODENAME is not set.'* ]]

    sed -i 's/^RELEASE_PREFIX=.*/RELEASE_PREFIX=${RELEASE_PREFIX}-release/' "$DEVICE_DEFAULTS"
    run_load_settings RELEASE_PREFIX
    [ "$status" -eq 1 ]
    [[ "$output" == *'[ERROR] RELEASE_PREFIX=${RELEASE_PREFIX}-release: its references never end'* ]]
}

@test "Should refuse a version the device configs do not support, even when the builder has a file for it, listing the supported ones" {
    echo 'LINEAGE_BRANCH=lineage-22.2-legacy' > "$BUILDER_VERSIONS/lineage-22.2.conf"

    LINEAGE_VERSION='22.2' run_load_settings WORK_DIR_NAME

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] No lineage-22.2.conf in $DEVICE_VERSIONS or $CUSTOM_VERSIONS (LINEAGE_VERSION=22.2): the device configs do not support this version. Available: 23.2"* ]]
}

@test "Should refuse a line that is not KEY=VALUE" {
    echo 'SYNC JOBS 4' >> "$DEVICE_DEFAULTS"

    run_load_settings SYNC_JOBS

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] $DEVICE_DEFAULTS line 2: expected KEY=VALUE, got: SYNC JOBS 4"* ]]
}
