#!/usr/bin/env bash

# Makes the device configs available on $DEVICE_CONFIGS_DIR, before the settings are loaded. They
# come from one of two places, never both:
#   - a folder mounted on $DEVICE_CONFIGS_DIR (a local clone, to experiment), used as it is;
#   - the git repository at DEVICE_CONFIGS_URL, fetched again on every start and checked out at
#     DEVICE_CONFIGS_REF: a tag, a branch or a commit hash (a commit pins the device configs). An
#     empty DEVICE_CONFIGS_REF means the default branch of the repository.
# The clone lives in the container, not in the build folder: it is small, and fetched again anyway.
#
# Run by entrypoint.sh, as root, before every start.

#############################################
#   Init Script
#############################################

SCRIPT_PATH=$(realpath "$0")
SCRIPT_DIRECTORY=$(dirname "$SCRIPT_PATH")

# shellcheck source=../utils/init_script.sh
source "$SCRIPT_DIRECTORY/../utils/init_script.sh"

require DEVICE_CONFIGS_DIR

#############################################
#   Print the commit of the clone that DEVICE_CONFIGS_REF names: a tag, a branch or a commit
#   hash, in that order; the default branch when it is empty; nothing when it names none
# Usage: resolve_reference
#############################################

resolve_reference() {
    local reference="${DEVICE_CONFIGS_REF:-}"
    if [[ -z "$reference" ]]; then
        git -C "$DEVICE_CONFIGS_DIR" rev-parse --verify -q 'refs/remotes/origin/HEAD^{commit}' || true
        return 0
    fi
    git -C "$DEVICE_CONFIGS_DIR" rev-parse --verify -q "refs/tags/$reference^{commit}" \
        || git -C "$DEVICE_CONFIGS_DIR" rev-parse --verify -q "refs/remotes/origin/$reference^{commit}" \
        || { [[ "$reference" =~ ^[0-9a-fA-F]{7,40}$ ]] && git -C "$DEVICE_CONFIGS_DIR" rev-parse --verify -q "$reference^{commit}"; } \
        || true
}

#############################################
#   Fetch the repository at DEVICE_CONFIGS_URL into $DEVICE_CONFIGS_DIR, and check out DEVICE_CONFIGS_REF
# Usage: clone_device_configs
#############################################

clone_device_configs() {
    local commit
    mkdir -p "$DEVICE_CONFIGS_DIR"
    git -C "$DEVICE_CONFIGS_DIR" init -q
    git -C "$DEVICE_CONFIGS_DIR" remote remove origin 2>/dev/null || true
    git -C "$DEVICE_CONFIGS_DIR" remote add origin "$DEVICE_CONFIGS_URL"
    # Every branch and tag: the repository is small, and a commit hash can only be found among them.
    git -C "$DEVICE_CONFIGS_DIR" fetch -q --force --prune origin '+refs/heads/*:refs/remotes/origin/*' '+refs/tags/*:refs/tags/*' \
        || error_exit "Could not fetch the device configs from $DEVICE_CONFIGS_URL."
    [[ -n "${DEVICE_CONFIGS_REF:-}" ]] || git -C "$DEVICE_CONFIGS_DIR" remote set-head origin --auto >/dev/null \
        || error_exit "Could not find the default branch of $DEVICE_CONFIGS_URL."
    commit="$(resolve_reference)"
    [[ -n "$commit" ]] \
        || error_exit "DEVICE_CONFIGS_REF=${DEVICE_CONFIGS_REF:-} is no tag, branch or commit of $DEVICE_CONFIGS_URL."
    git -C "$DEVICE_CONFIGS_DIR" checkout -q --force --detach "$commit"
    git -C "$DEVICE_CONFIGS_DIR" clean -q -ffdx
    log "SUCCESS" "Device configs: $DEVICE_CONFIGS_URL at ${DEVICE_CONFIGS_REF:-its default branch} ($(git -C "$DEVICE_CONFIGS_DIR" rev-parse --short HEAD))."
}

#############################################
#   Prepare the Device Configs
#############################################

if mountpoint -q "$DEVICE_CONFIGS_DIR"; then
    [[ -z "${DEVICE_CONFIGS_URL:-}" ]] \
        || error_exit "Device configs are both mounted on $DEVICE_CONFIGS_DIR and set by DEVICE_CONFIGS_URL ($DEVICE_CONFIGS_URL): keep one of the two."
    log "INFO" "Device configs: the folder mounted on $DEVICE_CONFIGS_DIR."
    exit 0
fi

[[ -n "${DEVICE_CONFIGS_URL:-}" ]] \
    || error_exit "No device configs: mount their folder on $DEVICE_CONFIGS_DIR, or set DEVICE_CONFIGS_URL to the URL of their git repository."
clone_device_configs
