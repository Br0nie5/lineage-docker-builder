#!/usr/bin/env bash

# === HELPERS (source only, by init_script.sh) ===
#
# Checks of the settings a script reads from the environment. Each one stops the script with an
# error naming the setting.

#############################################
#   Require variables to be set and not empty
# Usage: require <variable name>...
#############################################

require() {
    local name
    for name in "$@"; do
        [[ -n "${!name:-}" ]] || error_exit "$name is not set. Set it in the environment of the container."
    done
}

#############################################
#   Require variables to be 'true' or 'false'
# Usage: require_boolean <variable name>...
#############################################

require_boolean() {
    local name
    for name in "$@"; do
        require "$name"
        case "${!name}" in
            true|false) ;;
            *) error_exit "$name must be 'true' or 'false' (got '${!name}')." ;;
        esac
    done
}

#############################################
#   Require variables to be whole numbers
# Usage: require_number <variable name>...
#############################################

require_number() {
    local name
    for name in "$@"; do
        require "$name"
        [[ "${!name}" =~ ^[0-9]+$ ]] || error_exit "$name must be a whole number (got '${!name}')."
    done
}
