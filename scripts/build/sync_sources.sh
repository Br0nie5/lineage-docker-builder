#!/usr/bin/env bash

# Downloads the projects of the source tree (repo sync), and says why when it cannot.
#
# Usage: sync_sources.sh
#
# Before the sync, checks that the LineageOS manifest ($LINEAGE_MANIFEST_URL) can be reached, so a
# host without network stops at once instead of after an hour of failing downloads.
# A first sync (no project checked out yet: about 100 GB to download) uses at most 2 jobs; the next
# ones use $SYNC_JOBS. repo retries each failed fetch $SYNC_RETRIES times.
# When the sync fails with several jobs, it runs once more with one job, which only downloads what
# is still missing. If that one succeeds, the build goes on, with a warning also written to
# $SYNC_WARNINGS_FILE. If it fails too, the first failed project is synced alone, verbosely: a
# project that syncs alone means GitHub cut the parallel downloads, otherwise git's own error is
# shown, with the fix when it is known. The reason is written to $STEP_FAILURE_FILE.

#############################################
#   Init Script
#############################################

SCRIPT_PATH=$(realpath "$0")
SCRIPT_DIRECTORY=$(dirname "$SCRIPT_PATH")

# shellcheck source=../utils/init_script.sh
source "$SCRIPT_DIRECTORY/../utils/init_script.sh"
# shellcheck source=work_paths.sh
source "$BUILD_DIRECTORY/work_paths.sh"

require LINEAGE_MANIFEST_URL
require_number SYNC_JOBS SYNC_RETRIES

# GitHub cuts or throttles many parallel downloads of a sync as large as a first one: with 4 jobs, a
# first 22.2 sync lost about 200 projects after an hour, and 2 jobs completed it.
FIRST_SYNC_MAX_JOBS=2

# The options of every repo sync of this script. A project dropped from the local manifests
# (microG's, after a switch to WITH_GMS=false) is removed even with local changes: its files are the
# build's own (the APKs microG's vendorsetup.sh downloads), and the patches were undone before the
# sync. Without --force-remove-dirty, repo refuses to remove the project and the sync fails.
REPO_SYNC_OPTIONS=(-c --no-clone-bundle --no-tags --force-remove-dirty "--retry-fetches=$SYNC_RETRIES")

# repo is a Python program: its print() output, piped to the log, would wait in a buffer until it
# exits, and land after its error messages. Unbuffered, the log keeps the order it printed in.
export PYTHONUNBUFFERED=1

#############################################
#   Record why the sync failed, for the verdict at the end of the log, and stop
# Usage: fail_sync <reason> <what to do>
#
# The reason starts in lower case: the verdict writes it after the name of the step.
#############################################

fail_sync() {
    printf '%s\n%s\n' "$1" "$2" > "$STEP_FAILURE_FILE"
    error_exit "${1^}. $2"
}

#############################################
#   Run repo sync with the given number of jobs, also writing its output to $SYNC_OUTPUT_FILE
# Usage: run_repo_sync <jobs> [<repo sync option or project>...]
#############################################

run_repo_sync() {
    local jobs="$1"
    shift
    repo sync -j"$jobs" "${REPO_SYNC_OPTIONS[@]}" "$@" 2>&1 | tee "$SYNC_OUTPUT_FILE"
}

#############################################
#   Print the projects a failed repo sync lists as failing, one path per line
# Usage: failed_projects <output of repo sync>
#
# repo ends a failed sync with "Failing repos (network):", then "Failing repos (checkout):", each
# followed by one project path per line.
#############################################

failed_projects() {
    awk '
        /^Failing repos \(/ { listing = 1; next }
        listing && /^[^ ]+$/ { print; next }
        { listing = 0 }
    ' "$1"
}

#############################################
#   Succeed when no project of the source tree is checked out yet: a first sync
# Usage: is_first_sync (from the source tree)
#############################################

# Every project's work tree has a .git, and an Android tree has many in its first levels (bionic,
# build/make). .repo holds repo's own copies, and out/ only build files.
is_first_sync() {
    [[ -z "$(find . -maxdepth 4 \( -path ./.repo -o -path ./out \) -prune -o -name .git -print -quit)" ]]
}

#############################################
#   Print the reason and the fix of a known git or repo error found in an output, on two lines
# Usage: explain_git_error <output file> <server>
#
#   explain_git_error "$SYNC_OUTPUT_FILE" github.com
#
# Returns 1, printing nothing, when the output holds none of the errors it knows.
#############################################

explain_git_error() {
    local output_file="$1" server="$2"
    if grep -qiE 'No space left on device' "$output_file"; then
        printf '%s\n%s\n' "the build folder is full" \
            "Free some space in the build folder, then start the container again."
    elif grep -qiE 'Could not resolve host|Temporary failure in name resolution|Name or service not known' "$output_file"; then
        printf '%s\n%s\n' "cannot reach $server: no network, or DNS" \
            "Check the network and the DNS of the host and of Docker, then start the container again."
    elif grep -qiE 'Failed to connect|Connection timed out|Network is unreachable|Connection refused' "$output_file"; then
        printf '%s\n%s\n' "cannot connect to $server: no network, a proxy or a firewall" \
            "Check the network of the host and of Docker, then start the container again."
    elif grep -qiE '(HTTP|error:) 429|Too Many Requests|rate limit' "$output_file"; then
        printf '%s\n%s\n' "$server refuses the downloads for now (429, rate limit)" \
            "Wait an hour before starting the container again, and lower SYNC_JOBS (now $SYNC_JOBS)."
    elif grep -qiE 'Authentication failed|could not read Username|terminal prompts disabled|Repository not found|returned error: 40[34]' "$output_file"; then
        printf '%s\n%s\n' "$server asks for credentials: the repository is private, renamed or removed" \
            "Check its URL and name in the local manifests of the device configs and of /custom."
    elif grep -qiE -- '--force-sync not enabled' "$output_file"; then
        printf '%s\n%s\n' "repo cannot update the local copy of the project: it was linked to another one" \
            "In a shell of the container (docker compose run --rm lineage-builder bash), run the 'repo sync --force-sync <project>' that repo names above, then start the container again."
    elif grep -qiE 'bad object|is corrupt|loose object|not a git repository|unable to read tree' "$output_file"; then
        printf '%s\n%s\n' "the local copy of the project is damaged" \
            "In a shell of the container, remove the project's folder and its .repo/projects/<project>.git, then start the container again: the sync downloads it again."
    elif grep -qiE 'early EOF|RPC failed|unexpected disconnect|Connection reset|transfer closed|recv error|SSL_read|HTTP/2 stream' "$output_file"; then
        printf '%s\n%s\n' "the connection to $server was cut during the download" \
            "Start the container again: the sync resumes. If it keeps failing, lower SYNC_JOBS (now $SYNC_JOBS)."
    else
        return 1
    fi
}

#############################################
#   Stop at once when the LineageOS manifest cannot be reached
# Usage: check_manifest_reachable
#############################################

check_manifest_reachable() {
    local host explanation
    host="${LINEAGE_MANIFEST_URL#*://}"
    host="${host%%/*}"
    # timeout: a host without network can hang on the connection for minutes.
    if GIT_TERMINAL_PROMPT=0 timeout 120 git ls-remote --heads "$LINEAGE_MANIFEST_URL" > /dev/null 2> "$SYNC_OUTPUT_FILE"; then
        return 0
    fi
    cat "$SYNC_OUTPUT_FILE" >&2
    if explanation="$(explain_git_error "$SYNC_OUTPUT_FILE" "$host")"; then
        fail_sync "${explanation%%$'\n'*}" "${explanation#*$'\n'}"
    fi
    fail_sync "cannot reach $host: no network, or DNS (git ls-remote $LINEAGE_MANIFEST_URL failed)" \
        "Check the network of the host and of Docker, and LINEAGE_MANIFEST_URL, then start the container again."
}

#############################################
#   Sync the first failed project alone, verbosely, and stop with the reason of the failure
# Usage: diagnose_failure <count of failed projects> <first failed project>
#############################################

diagnose_failure() {
    local count="$1" project="$2" git_error explanation
    log "INFO" "Syncing $project alone, verbosely, to find out why the sync failed."
    if run_repo_sync 1 -v "$project"; then
        fail_sync "$count project(s) could not be synced, but $project syncs alone: GitHub cut the parallel downloads (throttling)" \
            "Wait an hour before starting the container again, or lower SYNC_JOBS (now $SYNC_JOBS)."
    fi
    # Git's own errors, without repo's summary of the sync.
    while IFS= read -r git_error; do
        log "ERROR" "git: $git_error"
    done < <(grep -E '^(fatal|error): ' "$SYNC_OUTPUT_FILE" | grep -vE '^error: (Unable to fully sync|Downloading network changes failed|Checking out local projects failed|Updating )' || true)
    if explanation="$(explain_git_error "$SYNC_OUTPUT_FILE" "the server of $project")"; then
        fail_sync "$count project(s) could not be synced, and $project fails alone too: ${explanation%%$'\n'*}" "${explanation#*$'\n'}"
    fi
    fail_sync "$count project(s) could not be synced, and $project fails alone too" \
        "Read git's errors above, from the sync of $project alone."
}

#############################################
#   Main
#############################################

cd "$SOURCE_DIRECTORY"
rm -f "$SYNC_WARNINGS_FILE"
check_manifest_reachable

jobs="$SYNC_JOBS"
if is_first_sync; then
    log "INFO" "First sync of this source tree: about 100 GB to download, which takes hours."
    if [[ "$jobs" -gt "$FIRST_SYNC_MAX_JOBS" ]]; then
        jobs="$FIRST_SYNC_MAX_JOBS"
        log "INFO" "It uses -j$jobs instead of SYNC_JOBS=$SYNC_JOBS: GitHub cuts many parallel downloads of a sync that large. The next syncs use SYNC_JOBS."
    fi
fi

log "INFO" "repo sync -j$jobs, each fetch retried $SYNC_RETRIES time(s)."
if run_repo_sync "$jobs"; then
    exit 0
fi
mapfile -t projects < <(failed_projects "$SYNC_OUTPUT_FILE")

if [[ "${#projects[@]}" -gt 0 && "$jobs" -gt 1 ]]; then
    log "WARNING" "repo sync -j$jobs failed for ${#projects[@]} project(s). Running it once more with -j1, which only downloads what is still missing: GitHub often cuts many parallel downloads."
    if run_repo_sync 1; then
        warning="The sync with -j$jobs failed for ${#projects[@]} project(s), and the retry with -j1 completed it: SYNC_JOBS=$SYNC_JOBS may be too high for this connection."
        echo "$warning" > "$SYNC_WARNINGS_FILE"
        log "WARNING" "$warning"
        exit 0
    fi
    mapfile -t projects < <(failed_projects "$SYNC_OUTPUT_FILE")
fi

[[ "${#projects[@]}" -gt 0 ]] \
    || fail_sync "repo sync failed before downloading the projects" \
        "Fix the error repo prints above: often a local manifest of the device configs or of /custom."
diagnose_failure "${#projects[@]}" "${projects[0]}"
