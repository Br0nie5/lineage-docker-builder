#!/usr/bin/env bash

# Writes the local manifests of the source tree (.repo/local_manifests/), on every run, so they
# always match the settings:
#   - the device configs' manifests, $DEVICE_CONFIGS_DIR/manifests/<WORK_DIR_NAME>/*.xml, with the
#     user's, $CUSTOM_DIR/manifests/<WORK_DIR_NAME>/*.xml, on top: a user's manifest with the same
#     name replaces the device configs', and an empty one disables it. They add the projects that
#     roomservice does not fetch, such as the vendor blobs of an unofficial device. Both folders are
#     optional. The manifests the previous run copied are removed first (listed in
#     $COPIED_MANIFESTS_RECORD_FILE), so one gone from the device configs leaves the source tree.
#   - microG's, microg.xml, when WITH_GMS=true.
# roomservice.xml, written by breakfast, is left as it is.

#############################################
#   Init Script
#############################################

SCRIPT_PATH=$(realpath "$0")
SCRIPT_DIRECTORY=$(dirname "$SCRIPT_PATH")

# shellcheck source=../utils/init_script.sh
source "$SCRIPT_DIRECTORY/../utils/init_script.sh"
# shellcheck source=work_paths.sh
source "$BUILD_DIRECTORY/work_paths.sh"

require DEVICE_CONFIGS_DIR CUSTOM_DIR
require_boolean WITH_GMS

MANIFESTS_DIRECTORY="$SOURCE_DIRECTORY/.repo/local_manifests"
DEVICE_MANIFESTS_DIRECTORY="$DEVICE_CONFIGS_DIR/manifests/$WORK_DIR_NAME"
CUSTOM_MANIFESTS_DIRECTORY="$CUSTOM_DIR/manifests/$WORK_DIR_NAME"
mkdir -p "$MANIFESTS_DIRECTORY"

#############################################
#   Remove the manifests copied by the previous run
# Usage: remove_copied_manifests
#############################################

remove_copied_manifests() {
    local name
    [[ -f "$COPIED_MANIFESTS_RECORD_FILE" ]] || return 0
    while IFS= read -r name; do
        [[ -z "$name" ]] || rm -f "$MANIFESTS_DIRECTORY/$name"
    done < "$COPIED_MANIFESTS_RECORD_FILE"
    rm -f "$COPIED_MANIFESTS_RECORD_FILE"
}

#############################################
#   Copy the device configs' manifests, with the user's on top, and record their names
# Usage: copy_manifests
#############################################

copy_manifests() {
    local manifest name
    declare -A source_by_name=()
    for manifest in "$DEVICE_MANIFESTS_DIRECTORY"/*.xml "$CUSTOM_MANIFESTS_DIRECTORY"/*.xml; do
        [[ -f "$manifest" ]] && source_by_name[$(basename "$manifest")]="$manifest"
    done
    if [[ "${#source_by_name[@]}" -eq 0 ]]; then
        log "INFO" "No local manifests in $DEVICE_MANIFESTS_DIRECTORY or $CUSTOM_MANIFESTS_DIRECTORY."
        return 0
    fi
    for name in $(printf '%s\n' "${!source_by_name[@]}" | sort); do
        manifest="${source_by_name[$name]}"
        case "$name" in
            roomservice.xml|microg.xml) error_exit "$manifest: $name is the name of a manifest the build writes itself. Rename it." ;;
        esac
        if [[ ! -s "$manifest" ]]; then
            if [[ -f "$DEVICE_MANIFESTS_DIRECTORY/$name" ]]; then
                log "INFO" "Disabled by $CUSTOM_MANIFESTS_DIRECTORY: $name"
            else
                log "WARNING" "$manifest is empty but the device configs have no such manifest to disable (typo, or removed from the device configs)."
            fi
            continue
        fi
        cp "$manifest" "$MANIFESTS_DIRECTORY/$name"
        echo "$name" >> "$COPIED_MANIFESTS_RECORD_FILE"
        log "INFO" "Copied $manifest:"
        cat "$manifest"
    done
}

#############################################
#   Device Configs
#############################################

remove_copied_manifests
copy_manifests

#############################################
#   microG
#############################################

# microG's prebuilt apps go in vendor/partner_gms; LineageOS includes them when WITH_GMS=true
# (read from the environment by the build) and already allows restricted signature spoofing.
if [[ "$WITH_GMS" == true ]]; then
    require MICROG_REMOTE_URL MICROG_REPO MICROG_BRANCH
    cat > "$MANIFESTS_DIRECTORY/microg.xml" <<MANIFEST
<?xml version="1.0" encoding="UTF-8"?>
<manifest>
  <remote name="microg" fetch="$MICROG_REMOTE_URL" />
  <project name="$MICROG_REPO" path="vendor/partner_gms" remote="microg" revision="$MICROG_BRANCH" />
</manifest>
MANIFEST
    log "INFO" "Wrote $MANIFESTS_DIRECTORY/microg.xml:"
    cat "$MANIFESTS_DIRECTORY/microg.xml"
else
    rm -f "$MANIFESTS_DIRECTORY/microg.xml"
    log "INFO" "microG disabled: no vendor/partner_gms in this build."
fi
