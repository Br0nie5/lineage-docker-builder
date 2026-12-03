#!/usr/bin/env bash

# === VERDICT (source only) ===
#
# The last line of the log of a run of build_lineage.sh that did not succeed: the step it stopped in,
# whether anything was compiled, and what to do. Sourced after work_paths.sh:
#
#   source "$BUILD_DIRECTORY/verdict.sh"
#
# The step is the title last given to log_step (CURRENT_STEP). The patterns below match the titles
# build_lineage.sh gives its steps: keep them in step when a title changes.

#############################################
#   Print what to do after a failure in a step
# Usage: step_failure_hint <step>
#############################################

step_failure_hint() {
    case "$1" in
        checks)
            echo "Fix the file or the setting named above (device configs, /custom, adb or signing keys), then start the container again." ;;
        "repo init"*)
            echo "Check the network, and that LINEAGE_BRANCH ($LINEAGE_BRANCH) is a branch of LINEAGE_MANIFEST_URL." ;;
        "local manifests"*)
            echo "Fix the local manifest named above, in manifests/$WORK_DIR_NAME/ of the device configs or of /custom." ;;
        "repo sync"*)
            echo "Start the container again: the sync resumes where it stopped. If it fails the same way, lower SYNC_JOBS (now ${SYNC_JOBS:-unset})." ;;
        breakfast*)
            echo "The device tree or a project it needs is missing: check the local manifests of the device configs (manifests/$WORK_DIR_NAME/) and the errors above." ;;
        "pin projects")
            echo "Fix the pin named above, in pins/lineage-${LINEAGE_VERSION:-<version>}.pins of the device configs or of /custom." ;;
        *patches*)
            echo "Update or remove the patch named above (device configs or /custom): it no longer fits the synced sources." ;;
        "debug mode"*)
            echo "Check the adb public key mounted on /adb_keys." ;;
        "signing keys"*|signature)
            echo "Check the keys mounted on /signing_keys and SIGNING_KEYS_SUBJECT (see Signing in the README)." ;;
        build*)
            echo "Look for the first 'FAILED:' or 'error:' above: often a patch, or a file the device's vendor projects lack. The next start resumes the compilation." ;;
        snapshot|"release files")
            echo "The build itself succeeded: its zip is in out/target/product/$DEVICE/." ;;
        *)
            echo "Read the errors above, then start the container again." ;;
    esac
}

#############################################
#   Print how far the build got when a step failed: nothing compiled, compiling, or compiled
# Usage: step_compile_state <step>
#############################################

step_compile_state() {
    case "$1" in
        build*) echo "The compilation had started." ;;
        signature|"ccache statistics"*|snapshot|"release files") echo "The build was compiled." ;;
        *) echo "Nothing was compiled." ;;
    esac
}

#############################################
#   Log the verdict of a run that did not succeed, as one line; nothing for a successful one
# Usage: log_verdict <exit status of the run>
#
#   log_verdict 1
#   # [ERROR] Failed at step "repo sync": 207 project(s) could not be synced, ... Nothing was
#   # compiled. Wait an hour before ... Full log: /build/lineage-23.2/build.log
#
# The reason and the hint come from $STEP_FAILURE_FILE when the failed step wrote one.
#############################################

log_verdict() {
    local exit_status="$1" step="${CURRENT_STEP:-start}" reason="" hint=""
    [[ "$exit_status" -ne 0 ]] || return 0
    if [[ "$exit_status" -eq 130 || "$exit_status" -eq 143 ]]; then
        log "WARNING" "Stopped at step \"$step\" (docker stop or Ctrl-C). $(step_compile_state "$step") Start the container again to resume."
        return 0
    fi
    if [[ -s "$STEP_FAILURE_FILE" ]]; then
        { IFS= read -r reason; IFS= read -r hint; } < "$STEP_FAILURE_FILE" || true
    fi
    [[ -n "$reason" ]] || reason="exit code $exit_status, see the errors above"
    [[ -n "$hint" ]] || hint="$(step_failure_hint "$step")"
    log "ERROR" "Failed at step \"$step\": $reason. $(step_compile_state "$step") $hint Full log: $BUILD_LOG_FILE"
}
