#!/usr/bin/env bash

# Entry point of the image. Makes the device configs available (prepare_device_configs.sh), loads
# the settings (load_settings.sh), refuses to start unless the build folder is usable
# (check_build_dir.sh), then runs the command (build_lineage.sh by default) as the owner of the build
# folder, from the source tree of the version.

#############################################
#   Init Script
#############################################

SCRIPT_PATH=$(realpath "$0")
SCRIPT_DIRECTORY=$(dirname "$SCRIPT_PATH")

# shellcheck source=../utils/init_script.sh
source "$SCRIPT_DIRECTORY/../utils/init_script.sh"

#############################################
#   Device Configs, Settings and Build Folder
#############################################

"$DOCKER_DIRECTORY/prepare_device_configs.sh"
# shellcheck source=load_settings.sh
source "$DOCKER_DIRECTORY/load_settings.sh"
# shellcheck source=../build/work_paths.sh
source "$BUILD_DIRECTORY/work_paths.sh"

"$DOCKER_DIRECTORY/check_build_dir.sh"

export HOME="$WORK_DIRECTORY/home" TMPDIR="$WORK_DIRECTORY/tmp" CCACHE_DIR="$WORK_DIRECTORY/ccache"

#############################################
#   Run as the Owner of the Build Folder
#############################################

# The build runs as the owner of the build folder, so every file it writes there belongs to that user.
# ssh (used by repo) refuses to run if the current UID has no /etc/passwd entry, hence the user.
as_builder=()
if [[ "$(id -u)" -eq 0 ]]; then
    user_id="$(stat -c %u "$BUILD_MOUNT")"
    group_id="$(stat -c %g "$BUILD_MOUNT")"
    [[ "$user_id" -ne 0 ]] || error_exit "$BUILD_MOUNT belongs to root. The build runs as the owner of the build folder: on the host, run sudo chown \"\$(id -un):\" <build folder>"
    getent group "$group_id" >/dev/null || groupadd -o -g "$group_id" builder
    getent passwd "$user_id" >/dev/null || useradd -o -u "$user_id" -g "$group_id" -M -d "$HOME" -s /bin/bash builder
    as_builder=(setpriv --reuid="$user_id" --regid="$group_id" --clear-groups --)
fi

"${as_builder[@]}" test -w "$BUILD_MOUNT" || error_exit "$BUILD_MOUNT is not writable by its owner (uid $(stat -c %u "$BUILD_MOUNT"))."
"${as_builder[@]}" mkdir -p "$SOURCE_DIRECTORY" "$HOME" "$TMPDIR" "$CCACHE_DIR"
cd "$SOURCE_DIRECTORY"

exec "${as_builder[@]}" "$@"
