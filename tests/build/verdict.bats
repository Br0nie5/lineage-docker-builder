#!/usr/bin/env bats

# Tests of scripts/build/verdict.sh: the last line of the log of a run that did not succeed. The file
# is sourced by a shell that goes through steps with log_step, as build_lineage.sh does, then logs the
# verdict of the exit status it is given.

load '../test_helper'

setup() {
    export BUILD_MOUNT="$BATS_TEST_TMPDIR/build"
    export WORK_DIR_NAME='lineage-23.2'
    export LINEAGE_VERSION='23.2'
    export LINEAGE_BRANCH='lineage-23.2'
    export DEVICE='phone'
    export SYNC_JOBS=4
    WORK_DIRECTORY="$BUILD_MOUNT/lineage-23.2"
    mkdir -p "$WORK_DIRECTORY/tmp"
}

#############################################
#   Run shell code after sourcing verdict.sh, as build_lineage.sh does
# Usage: run_verdict <shell code>
#############################################

run_verdict() {
    run bash -c '
        SCRIPT_PATH="$1"
        source "$(dirname "$SCRIPT_PATH")/../utils/init_script.sh"
        source "$BUILD_DIRECTORY/work_paths.sh"
        source "$BUILD_DIRECTORY/verdict.sh"
        eval "$2"
    ' build_lineage "$SCRIPTS_DIRECTORY/build/build_lineage.sh" "$1"
}

@test "Should name the failed step with the reason and the hint it wrote, and that nothing was compiled" {
    printf '%s\n%s\n' "207 project(s) could not be synced" "Lower SYNC_JOBS." > "$WORK_DIRECTORY/tmp/step-failure"

    run_verdict 'log_step "checks"; log_step "repo sync"; log_verdict 1'

    [ "$status" -eq 0 ]
    [ "${lines[-1]}" = "[ERROR] Failed at step \"repo sync\": 207 project(s) could not be synced. Nothing was compiled. Lower SYNC_JOBS. Full log: $WORK_DIRECTORY/build.log" ]
}

@test "Should give the exit code and the step's own hint when the step wrote no reason" {
    run_verdict 'log_step "pin projects"; log_verdict 1'
    [ "${lines[-1]}" = "[ERROR] Failed at step \"pin projects\": exit code 1, see the errors above. Nothing was compiled. Fix the pin named above, in pins/lineage-23.2.pins of the device configs or of /custom. Full log: $WORK_DIRECTORY/build.log" ]

    run_verdict 'log_step "build (brunch phone)"; log_verdict 2'
    [[ "${lines[-1]}" == "[ERROR] Failed at step \"build (brunch phone)\": exit code 2, see the errors above. The compilation had started. Look for the first 'FAILED:'"* ]]

    run_verdict 'log_step "signature"; log_verdict 1'
    [[ "${lines[-1]}" == *" The build was compiled. Check the keys mounted on /signing_keys"* ]]
}

@test "Should say nothing after a successful run, and that a stopped run resumes" {
    run_verdict 'log_step "snapshot"; log_verdict 0'
    [ "$output" = "$(printf '\n--- snapshot ---')" ]

    run_verdict 'log_step "breakfast phone"; log_verdict 143'
    [ "${lines[-1]}" = "[WARNING] Stopped at step \"breakfast phone\" (docker stop or Ctrl-C). Nothing was compiled. Start the container again to resume." ]
}
