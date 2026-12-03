#!/usr/bin/env bash

# === LOAD_SETTINGS (source only) ===
#
# Loads the settings into the environment, and exports them. Sourced after init_script.sh, once
# the device configs are on $DEVICE_CONFIGS_DIR (prepare_device_configs.sh):
#
#   source "$DOCKER_DIRECTORY/load_settings.sh"
#
# Settings, highest priority first, setting by setting:
#   1. the environment of the container;
#   2. the user's version file, $CUSTOM_DIR/confs/versions/lineage-$LINEAGE_VERSION.conf;
#   3. the device configs: $DEVICE_CONFIGS_DIR/confs/versions/lineage-$LINEAGE_VERSION.conf, then
#      $DEVICE_CONFIGS_DIR/confs/defaults.conf;
#   4. the builder: $CONFS_DIR/versions/lineage-$LINEAGE_VERSION.conf, then $CONFS_DIR/defaults.conf.
# LINEAGE_VERSION itself comes from the environment, the device configs' defaults.conf or the
# builder's. The version must have a file in the device configs or in $CUSTOM_DIR: the versions a
# device supports are those it has a file for, even an empty one. Every other file is optional.
# Each file holds KEY=VALUE lines, read as they are (no quotes, no shell). A value read from a file
# can hold ${NAME}: once every layer is loaded, it is replaced by the value of the setting NAME,
# whichever layer set it (WORK_DIR_NAME=lineage-${LINEAGE_VERSION}). A value of the environment is
# taken as it is.

# The settings loaded from the files, whose references resolve_references replaces.
loaded_settings=()

#############################################
#   Export each KEY=VALUE line of a settings file, unless KEY is already set, and add KEY to
#   loaded_settings
# Usage: load_settings_file <file>
#############################################

load_settings_file() {
    local line key line_number=0
    while IFS= read -r line || [[ -n "$line" ]]; do
        line_number=$((line_number + 1))
        case "$line" in ''|'#'*) continue ;; esac
        key="${line%%=*}"
        [[ "$line" == *=* && "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] \
            || error_exit "$1 line $line_number: expected KEY=VALUE, got: $line"
        [[ -n "${!key+set}" ]] || { export "${line?}"; loaded_settings+=("$key"); }
    done < "$1"
}

#############################################
#   Replace each ${NAME} in the loaded settings by the value of the setting NAME, references in that
#   value included
# Usage: resolve_references
#############################################

resolve_references() {
    local name value reference replacement replacement_count
    for name in "${loaded_settings[@]}"; do
        value="${!name}"
        replacement_count=0
        while [[ "$value" =~ \$\{([A-Za-z_][A-Za-z0-9_]*)\} ]]; do
            reference="${BASH_REMATCH[1]}"
            [[ -n "${!reference+set}" ]] || error_exit "$name=${!name}: the setting $reference is not set."
            replacement_count=$((replacement_count + 1))
            [[ "$replacement_count" -le 20 ]] || error_exit "$name=${!name}: its references never end (a setting that references itself?)."
            replacement="${!reference}"
            value="${value//"\${$reference}"/"$replacement"}"
        done
        export "$name=$value"
    done
}

#############################################
#   Print the value of a setting in a settings file, or nothing when the file or the setting is missing
# Usage: setting_in_file <file> <setting>
#############################################

setting_in_file() {
    [[ -f "$1" ]] || return 0
    sed -n "s/^$2=//p" "$1" | head -n1
}

#############################################
#   Load the Settings
#############################################

require CONFS_DIR DEVICE_CONFIGS_DIR CUSTOM_DIR

if [[ -z "${LINEAGE_VERSION+set}" ]]; then
    LINEAGE_VERSION="$(setting_in_file "$DEVICE_CONFIGS_DIR/confs/defaults.conf" LINEAGE_VERSION)"
    [[ -n "$LINEAGE_VERSION" ]] || LINEAGE_VERSION="$(setting_in_file "$CONFS_DIR/defaults.conf" LINEAGE_VERSION)"
    export LINEAGE_VERSION
fi
require LINEAGE_VERSION

version_file_name="lineage-$LINEAGE_VERSION.conf"
[[ -f "$CUSTOM_DIR/confs/versions/$version_file_name" || -f "$DEVICE_CONFIGS_DIR/confs/versions/$version_file_name" ]] \
    || error_exit "No $version_file_name in $DEVICE_CONFIGS_DIR/confs/versions or $CUSTOM_DIR/confs/versions (LINEAGE_VERSION=$LINEAGE_VERSION): the device configs do not support this version. Available: $(find "$DEVICE_CONFIGS_DIR/confs/versions" "$CUSTOM_DIR/confs/versions" -maxdepth 1 -name 'lineage-*.conf' 2>/dev/null | sed 's|.*/lineage-||; s|\.conf$||' | sort -u | tr '\n' ' ' || true)"

# The first value loaded wins: the files go from the highest priority to the lowest.
for file in \
    "$CUSTOM_DIR/confs/versions/$version_file_name" \
    "$DEVICE_CONFIGS_DIR/confs/versions/$version_file_name" \
    "$DEVICE_CONFIGS_DIR/confs/defaults.conf" \
    "$CONFS_DIR/versions/$version_file_name" \
    "$CONFS_DIR/defaults.conf"; do
    [[ ! -f "$file" ]] || load_settings_file "$file"
done
resolve_references
require WORK_DIR_NAME LINEAGE_BRANCH
unset file version_file_name loaded_settings
