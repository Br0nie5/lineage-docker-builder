#!/usr/bin/env bats

# Tests of the utils every script sources through scripts/utils/init_script.sh: the directories,
# the strict mode, logger.sh and helpers.sh. Each test runs a small script in a new shell, which
# sources init_script.sh the way the scripts do.

load '../test_helper'

#############################################
#   Run shell code after sourcing init_script.sh, as a script of scripts/build/ would
# Usage: run_with_init <shell code>
#############################################

run_with_init() {
    run bash -c '
        SCRIPT_PATH="$1"
        source "$(dirname "$SCRIPT_PATH")/../utils/init_script.sh"
        eval "$2"
    ' script "$SCRIPTS_DIRECTORY/build/a_build_step.sh" "$1"
}

@test "Should define the directories of the scripts from where init_script.sh is" {
    run_with_init 'echo "$SCRIPT_NAME $SCRIPTS_DIRECTORY $UTILS_DIRECTORY $BUILD_DIRECTORY $DOCKER_DIRECTORY"'

    [ "$status" -eq 0 ]
    [ "$output" = "a_build_step $SCRIPTS_DIRECTORY $SCRIPTS_DIRECTORY/utils $SCRIPTS_DIRECTORY/build $SCRIPTS_DIRECTORY/docker" ]
}

@test "Should stop on a failing command, an unset variable or a failing command substitution" {
    run_with_init 'false; echo "still running"'
    [ "$status" -ne 0 ]
    [[ "$output" != *"still running"* ]]

    run_with_init 'echo "$UNSET_SETTING"; echo "still running"'
    [ "$status" -ne 0 ]
    [[ "$output" != *"still running"* ]]

    run_with_init 'value="$(false; echo "after the failure")"; echo "still running"'
    [ "$status" -ne 0 ]
    [[ "$output" != *"still running"* ]]
}

@test "Should log a message as [LEVEL] message, and refuse an unknown level or an empty message" {
    run_with_init 'log "INFO" "Hello"; log "NOPE" "Hello"; log "WARNING" ""'

    [ "$status" -eq 0 ]
    [ "$output" = "$(printf "[INFO] Hello\n[ERROR] Unknown log_level 'NOPE' with message: 'Hello'\n[ERROR] Empty log_message with level: 'WARNING'")" ]
}

@test "Should log the title of a step after a blank line, and keep it as the current step until the next one" {
    run_with_init 'echo "before: [$CURRENT_STEP]"; log_step "first step"; log_step "second step"; echo "current: $CURRENT_STEP"'

    [ "$status" -eq 0 ]
    [ "$output" = "$(printf 'before: []\n\n--- first step ---\n\n--- second step ---\ncurrent: second step')" ]
}

@test "Should log an error and exit with the code 1 on error_exit" {
    run_with_init 'error_exit "Something broke"; echo "still running"'

    [ "$status" -eq 1 ]
    [ "$output" = "[ERROR] Something broke" ]
}

@test "Should require every setting to be set and not empty" {
    SET_SETTING='value' run_with_init 'require SET_SETTING; echo "passed"'
    [ "$output" = "passed" ]

    EMPTY_SETTING='' run_with_init 'require EMPTY_SETTING'
    [ "$status" -eq 1 ]
    [ "$output" = "[ERROR] EMPTY_SETTING is not set. Set it in the environment of the container." ]
}

@test "Should require a boolean setting to be true or false" {
    FIRST_FLAG=true SECOND_FLAG=false run_with_init 'require_boolean FIRST_FLAG SECOND_FLAG; echo "passed"'
    [ "$output" = "passed" ]

    FLAG=yes run_with_init 'require_boolean FLAG'
    [ "$status" -eq 1 ]
    [ "$output" = "[ERROR] FLAG must be 'true' or 'false' (got 'yes')." ]
}

@test "Should require a number setting to be a whole number" {
    SIZE=350000000000 run_with_init 'require_number SIZE; echo "passed"'
    [ "$output" = "passed" ]

    SIZE=350G run_with_init 'require_number SIZE'
    [ "$status" -eq 1 ]
    [ "$output" = "[ERROR] SIZE must be a whole number (got '350G')." ]
}
