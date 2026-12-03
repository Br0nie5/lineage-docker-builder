#!/usr/bin/env bash

# Makes a debug build trust the adb public keys of $ADB_KEYS_FILE from the first boot.
#
# Usage:
#   adb_keys.sh check     checks that $ADB_KEYS_FILE holds adb public keys only, one per line
#   adb_keys.sh install   copies it next to the device tree's device.mk, where the DEBUG patch of
#                         the device tree reads it; it is removed with the patches by
#                         'patches.sh undo'

#############################################
#   Init Script
#############################################

SCRIPT_PATH=$(realpath "$0")
SCRIPT_DIRECTORY=$(dirname "$SCRIPT_PATH")

# shellcheck source=../utils/init_script.sh
source "$SCRIPT_DIRECTORY/../utils/init_script.sh"
# shellcheck source=work_paths.sh
source "$BUILD_DIRECTORY/work_paths.sh"

require ADB_KEYS_FILE

#############################################
#   Print the number of keys in $ADB_KEYS_FILE
# Usage: count_keys
#############################################

count_keys() {
    grep -c '[^[:space:]]' "$ADB_KEYS_FILE"
}

#############################################
#   Check that $ADB_KEYS_FILE holds adb public keys only
# Usage: check_keys
#############################################

check_keys() {
    local line line_number=0
    [[ -f "$ADB_KEYS_FILE" ]] || error_exit "IS_DEBUG_MODE=true but $ADB_KEYS_FILE does not exist. Mount your adb public key there (e.g. -v ~/.android/adbkey.pub:$ADB_KEYS_FILE:ro)."
    [[ -s "$ADB_KEYS_FILE" ]] || error_exit "$ADB_KEYS_FILE is empty."
    ! grep -q 'PRIVATE KEY' "$ADB_KEYS_FILE" || error_exit "$ADB_KEYS_FILE contains a PRIVATE key. Use adbkey.pub only."
    while IFS= read -r line || [[ -n "$line" ]]; do
        line_number=$((line_number + 1))
        [[ -n "${line//[[:space:]]/}" ]] || continue
        # An adb public key is one long base64 string (about 700 characters), optionally followed by a name.
        [[ "$line" =~ ^[A-Za-z0-9+/]{500,}={0,2}([[:space:]].*)?$ ]] \
            || error_exit "$ADB_KEYS_FILE line $line_number does not look like an adb public key (use adbkey.pub, never the private adbkey)."
    done < "$ADB_KEYS_FILE"
    log "SUCCESS" "Debug mode: $(count_keys) adb key(s) from $ADB_KEYS_FILE will be trusted by this build."
}

#############################################
#   Copy $ADB_KEYS_FILE into the device tree, and record it for 'patches.sh undo'
# Usage: install_keys
#############################################

install_keys() {
    local device_directory
    device_directory="$(device_tree_directory)"
    [[ -n "$device_directory" ]] || error_exit "Device tree device/*/$DEVICE not found."
    cp "$ADB_KEYS_FILE" "$SOURCE_DIRECTORY/$device_directory/adb_keys"
    mkdir -p "$APPLIED_PATCHES_DIRECTORY" && echo "$SOURCE_DIRECTORY/$device_directory/adb_keys" >> "$EXTRA_FILES_RECORD_FILE"
    log "SUCCESS" "Copied $(count_keys) adb key(s) to $device_directory/adb_keys (used by the DEBUG patches)."
}

#############################################
#   Main
#############################################

case "${1:-}" in
    check) check_keys ;;
    install) install_keys ;;
    *) error_exit "Usage: adb_keys.sh check|install" ;;
esac
