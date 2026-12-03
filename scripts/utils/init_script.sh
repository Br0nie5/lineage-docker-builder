#!/usr/bin/env bash

# === INIT_SCRIPT (source only) ===
#
# Common start of every script: strict error handling, the directories of the scripts, and the
# utils (logger.sh, helpers.sh). Every script sets SCRIPT_PATH, then sources it:
#
#   SCRIPT_PATH=$(realpath "$0")
#   SCRIPT_DIRECTORY=$(dirname "$SCRIPT_PATH")
#
#   source "$SCRIPT_DIRECTORY/../utils/init_script.sh"
#
# After it, any failing command, unset variable or failing part of a pipeline stops the script,
# command substitutions included, and words are split on new lines and tabs only.

# The variables are used by the scripts that source this file.
# shellcheck disable=SC2034

#############################################
#   Check if Already Sourced
#############################################

if [[ -n "${INIT_SCRIPT_SH_SOURCED-}" ]]; then
    return 0
fi

INIT_SCRIPT_SH_SOURCED=1

#############################################
#   Strict Bash Settings
#############################################

set -eEuo pipefail
shopt -s inherit_errexit
IFS=$'\n\t'

#############################################
#   Initialization Useful Variables
#############################################

SCRIPT_NAME=$(basename "$SCRIPT_PATH")
SCRIPT_NAME="${SCRIPT_NAME%.*}"

INIT_BASH_SOURCE_PATH=$(realpath "${BASH_SOURCE[0]}")
INIT_BASH_SOURCE_DIRECTORY=$(dirname "$INIT_BASH_SOURCE_PATH")

# The scripts folder, and its folders: shared utils, build steps, container scripts.
SCRIPTS_DIRECTORY=$(dirname "$INIT_BASH_SOURCE_DIRECTORY")
UTILS_DIRECTORY="$SCRIPTS_DIRECTORY/utils"
BUILD_DIRECTORY="$SCRIPTS_DIRECTORY/build"
DOCKER_DIRECTORY="$SCRIPTS_DIRECTORY/docker"

#############################################
#   Utils Sourced Functions
#############################################

# Should be above others to let them use logs
# shellcheck source=logger.sh
source "$UTILS_DIRECTORY/logger.sh"

# Should be below logger because it uses logs
# shellcheck source=helpers.sh
source "$UTILS_DIRECTORY/helpers.sh"
