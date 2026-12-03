#!/usr/bin/env bash

# Builds and pushes the builder image to ghcr.io.
# Used both locally (`bash scripts/docker/deploy_image.sh <tag>`, logged in to ghcr.io) and by the CD
# workflow, which only passes release versions (1.2.3).
# The image is built by a buildx builder of its own, removed when the script ends, whatever
# the outcome, with its build cache, so neither a BuildKit container nor its volume is left
# behind: each deployment builds from scratch.
# Not part of the image: .dockerignore leaves it out of the build context.
#
# Usage: deploy_image.sh <tag>
#   tag  Any valid docker tag but `latest`: a version (1.2.3, 1.2.3-rc.1) or anything for
#        testing (dev, nightly, issue-12-this-problem).
#        A version is published once: the script stops when the registry already has it.
#        Any other tag is replaced by each deployment.
#        `latest` is never asked for: a stable version (1.2.3) also gets it if it is the
#        highest stable version among the git tags, so releasing a fix (1.1.1) for an older
#        line never takes `latest` from 2.0.0.

#############################################
#   Init Script
#############################################

SCRIPT_PATH=$(realpath "$0")
SCRIPT_DIRECTORY=$(dirname "$SCRIPT_PATH")

# shellcheck source=../utils/init_script.sh
source "$SCRIPT_DIRECTORY/../utils/init_script.sh"

# ── Variables ──────────────────────────────────────────────────────────────────

# The repository, which is the build context of the image.
ROOT_DIRECTORY=$(dirname "$SCRIPTS_DIRECTORY")

IMAGE="ghcr.io/br0nie5/lineage-docker-builder"
TAG="${1:-}"
BUILDER_NAME="lineage-builder-deploy"
# The Android build tools only run on x86_64.
PLATFORM="linux/amd64"

STABLE_VERSION_PATTERN='^[0-9]+\.[0-9]+\.[0-9]+$'
VERSION_PATTERN='^[0-9]+\.[0-9]+\.[0-9]+(-.+)?$'

cd "$ROOT_DIRECTORY"

# ── Tags ───────────────────────────────────────────────────────────────────────

if [[ ! "$TAG" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$ ]]; then
    error_exit "Usage: $0 <tag> (e.g. 1.2.3, dev, issue-12-this-problem)"
fi

if [[ "$TAG" == "latest" ]]; then
    error_exit "latest is only given to the highest stable version: deploy that version instead"
fi

is_tag_published() {
    local inspection
    if inspection=$(docker buildx imagetools inspect "$IMAGE:$TAG" 2>&1); then
        return 0
    fi
    if [[ "$inspection" == "ERROR: $IMAGE:$TAG: not found" ]]; then
        return 1
    fi
    error_exit "Could not check whether $IMAGE:$TAG is already published: $inspection"
}

if [[ "$TAG" =~ $VERSION_PATTERN ]] && is_tag_published; then
    error_exit "$IMAGE:$TAG is already published, a version is never replaced"
fi

is_highest_stable_version() {
    local highest
    highest=$( (git tag --list; echo "$TAG") | grep -E "$STABLE_VERSION_PATTERN" | sort -V | tail -n 1)
    [[ "$highest" == "$TAG" ]]
}

TAGS=(-t "$IMAGE:$TAG")

if [[ "$TAG" =~ $STABLE_VERSION_PATTERN ]]; then
    if is_highest_stable_version; then
        TAGS+=(-t "$IMAGE:latest")
    else
        log "INFO" "$TAG is not the highest stable version, not tagging latest"
    fi
fi

# ── Build & push ───────────────────────────────────────────────────────────────

remove_builder() {
    docker buildx rm "$BUILDER_NAME" > /dev/null 2>&1 || true
}

# A deployment killed before its trap ran leaves its builder behind, and `create` refuses an existing name
remove_builder
trap remove_builder EXIT

docker buildx create --name "$BUILDER_NAME" --driver docker-container > /dev/null

docker buildx build --builder "$BUILDER_NAME" --platform "$PLATFORM" "${TAGS[@]}" . --push
