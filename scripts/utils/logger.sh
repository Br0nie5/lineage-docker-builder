#!/usr/bin/env bash

# === LOGGER (source only, by init_script.sh) ===
#
# Messages of the scripts, on the standard error, as "[LEVEL] message". They have no timestamp:
# build_lineage.sh adds one to every line of the build log.

#############################################
#   Log a message function
# Usage: log <level> <message>
# Level: SUCCESS|INFO|WARNING|ERROR|DEBUG
#############################################

log() {
    local log_level log_message
    log_level="$1"
    shift
    log_message="$*"

    case "$log_level" in
        SUCCESS|INFO|WARNING|ERROR|DEBUG) ;;
        *)
            log "ERROR" "Unknown log_level '$log_level' with message: '$log_message'"
            return 0
            ;;
    esac

    if [[ -z "$log_message" ]]; then
        log "ERROR" "Empty log_message with level: '$log_level'"
        return 0
    fi

    echo "[$log_level] $log_message" >&2
}

#############################################
#   Log an error and exit with error
# Usage: error_exit <message>
#############################################

error_exit() {
    log "ERROR" "$*"
    exit 1
}

#############################################
#   Log the title of a step of a long script, after a blank line, and record it as the current step
# Usage: log_step <title>
#
# The title stays in CURRENT_STEP until the next step, so the script can name the step it stopped
# in (build_lineage.sh ends a failed run with it).
#############################################

# CURRENT_STEP is read by the scripts that source this file.
# shellcheck disable=SC2034
CURRENT_STEP=""

# shellcheck disable=SC2034
log_step() {
    CURRENT_STEP="$*"
    echo >&2
    echo "--- $* ---" >&2
}
