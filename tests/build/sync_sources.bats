#!/usr/bin/env bats

# Tests of scripts/build/sync_sources.sh: the network check, the jobs of a first sync, the retry with
# one job and the diagnosis of a failed sync. `repo` is a stub that records its arguments and answers
# each kind of sync (with several jobs, with one, of one project alone) as the test says. The
# LineageOS manifest is a local git project, so the network check passes without the network.

load '../test_helper'

setup() {
    setup_stubs
    export BUILD_MOUNT="$BATS_TEST_TMPDIR/build"
    export WORK_DIR_NAME='lineage-23.2'
    export SYNC_JOBS=4
    export SYNC_RETRIES=3
    export LINEAGE_MANIFEST_URL="$BATS_TEST_TMPDIR/manifest"
    create_git_project "$LINEAGE_MANIFEST_URL"
    WORK_DIRECTORY="$BUILD_MOUNT/lineage-23.2"
    SOURCE_DIRECTORY="$WORK_DIRECTORY/src"
    mkdir -p "$SOURCE_DIRECTORY/.repo" "$WORK_DIRECTORY/tmp"
    REPO_CALLS="$BATS_TEST_TMPDIR/repo-calls"
    # The end of the output of a repo sync that failed for two projects.
    FAILED_SYNC_OUTPUT="$BATS_TEST_TMPDIR/failed-sync-output"
    cat > "$FAILED_SYNC_OUTPUT" <<'OUTPUT'
error: Unable to fully sync the tree
error: Downloading network changes failed.
Failing repos (network):
device/acme/phone
vendor/acme/phone
Try re-running with "-j1 --fail-fast" to exit at the first error.
================================================================================
Repo command failed due to the following `SyncError` errors:
Unable to remote fetch project Acme/android_device_acme_phone
Unable to remote fetch project Acme/proprietary_vendor_acme_phone
OUTPUT
}

#############################################
#   Replace repo by a stub that records its arguments and runs the given code for each kind of sync
# Usage: stub_repo <code for a sync with several jobs> <code for -j1> <code for one project alone>
#############################################

stub_repo() {
    stub_command repo "echo \"\$*\" >> '$REPO_CALLS'
case \"\$*\" in
    *' -v '*) $3 ;;
    'sync -j1 '*) $2 ;;
    *) $1 ;;
esac"
}

#############################################
#   Check out a project in the source tree, so the next sync is not a first one
# Usage: check_out_a_project
#############################################

check_out_a_project() {
    mkdir -p "$SOURCE_DIRECTORY/device/acme/phone/.git"
}

@test "Should sync a new source tree with at most 2 jobs, and retry each fetch SYNC_RETRIES times" {
    stub_repo 'exit 0' 'exit 0' 'exit 0'

    run "$SCRIPTS_DIRECTORY/build/sync_sources.sh"

    [ "$status" -eq 0 ]
    [[ "$output" == *"[INFO] First sync of this source tree: about 100 GB to download"* ]]
    [[ "$output" == *"[INFO] It uses -j2 instead of SYNC_JOBS=4"* ]]
    [ "$(cat "$REPO_CALLS")" = "sync -j2 -c --no-clone-bundle --no-tags --force-remove-dirty --retry-fetches=3" ]
}

@test "Should sync with SYNC_JOBS once a project is checked out" {
    check_out_a_project
    stub_repo 'exit 0' 'exit 0' 'exit 0'

    run "$SCRIPTS_DIRECTORY/build/sync_sources.sh"

    [ "$status" -eq 0 ]
    [[ "$output" != *"First sync"* ]]
    [ "$(cat "$REPO_CALLS")" = "sync -j4 -c --no-clone-bundle --no-tags --force-remove-dirty --retry-fetches=3" ]
}

@test "Should go on after a failed parallel sync that one job completes, recording the warning repeated at the end of the log" {
    check_out_a_project
    stub_repo "cat '$FAILED_SYNC_OUTPUT'; exit 1" 'exit 0' 'exit 0'

    run "$SCRIPTS_DIRECTORY/build/sync_sources.sh"

    [ "$status" -eq 0 ]
    [[ "$output" == *"[WARNING] repo sync -j4 failed for 2 project(s). Running it once more with -j1"* ]]
    [ "$(cut -d ' ' -f 2 "$REPO_CALLS" | tr '\n' ' ')" = "-j4 -j1 " ]
    [ "$(cat "$WORK_DIRECTORY/tmp/sync-warnings")" = "The sync with -j4 failed for 2 project(s), and the retry with -j1 completed it: SYNC_JOBS=4 may be too high for this connection." ]
}

@test "Should blame GitHub's throttling when the first failed project syncs alone" {
    check_out_a_project
    stub_repo "cat '$FAILED_SYNC_OUTPUT'; exit 1" "cat '$FAILED_SYNC_OUTPUT'; exit 1" 'exit 0'

    run "$SCRIPTS_DIRECTORY/build/sync_sources.sh"

    [ "$status" -eq 1 ]
    [ "$(tail -n 1 "$REPO_CALLS")" = "sync -j1 -c --no-clone-bundle --no-tags --force-remove-dirty --retry-fetches=3 -v device/acme/phone" ]
    [ "$(cat "$WORK_DIRECTORY/tmp/step-failure")" = "$(printf '%s\n%s' \
        "2 project(s) could not be synced, but device/acme/phone syncs alone: GitHub cut the parallel downloads (throttling)" \
        "Wait an hour before starting the container again, or lower SYNC_JOBS (now 4).")" ]
    [ ! -e "$WORK_DIRECTORY/tmp/sync-warnings" ]
}

@test "Should show git's error and its fix when the first failed project fails alone too" {
    check_out_a_project
    git_error="fatal: unable to access 'https://git.example.com/device/': Could not resolve host: git.example.com"
    stub_repo "cat '$FAILED_SYNC_OUTPUT'; exit 1" "cat '$FAILED_SYNC_OUTPUT'; exit 1" "echo \"$git_error\"; exit 1"

    run "$SCRIPTS_DIRECTORY/build/sync_sources.sh"

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] git: $git_error"* ]]
    [ "$(head -n 1 "$WORK_DIRECTORY/tmp/step-failure")" = "2 project(s) could not be synced, and device/acme/phone fails alone too: cannot reach the server of device/acme/phone: no network, or DNS" ]
}

@test "Should stop with repo's error, without retrying, when the sync fails before downloading the projects" {
    check_out_a_project
    stub_repo "echo 'error: duplicate path device/acme/phone in local manifest'; exit 1" 'exit 0' 'exit 0'

    run "$SCRIPTS_DIRECTORY/build/sync_sources.sh"

    [ "$status" -eq 1 ]
    [ "$(wc -l < "$REPO_CALLS")" -eq 1 ]
    [[ "$output" == *"[ERROR] Repo sync failed before downloading the projects. Fix the error repo prints above"* ]]
}

@test "Should stop before the sync when the LineageOS manifest cannot be reached" {
    export LINEAGE_MANIFEST_URL='https://git.example.com/manifest.git'
    stub_command git 'echo "fatal: unable to access https://git.example.com/manifest.git/: Could not resolve host: git.example.com" >&2; exit 128'
    stub_repo 'exit 0' 'exit 0' 'exit 0'

    run "$SCRIPTS_DIRECTORY/build/sync_sources.sh"

    [ "$status" -eq 1 ]
    [ ! -e "$REPO_CALLS" ]
    [[ "$output" == *"[ERROR] Cannot reach git.example.com: no network, or DNS. Check the network and the DNS"* ]]
}

@test "Should refuse a SYNC_RETRIES that is not a whole number" {
    stub_repo 'exit 0' 'exit 0' 'exit 0'

    SYNC_RETRIES=three run "$SCRIPTS_DIRECTORY/build/sync_sources.sh"

    [ "$status" -eq 1 ]
    [ "$output" = "[ERROR] SYNC_RETRIES must be a whole number (got 'three')." ]
}
