ARG UBUNTU_VERSION=22.04
FROM ubuntu:${UBUNTU_VERSION}

ENV DEBIAN_FRONTEND=noninteractive

# Optional Ubuntu package mirror (e.g. http://fr.archive.ubuntu.com/ubuntu): replaces
# archive.ubuntu.com and security.ubuntu.com while the packages are installed.
ARG UBUNTU_MIRROR=
# Compare with "Install the build packages" on wiki.lineageos.org and add anything missing.
RUN if [ -n "$UBUNTU_MIRROR" ]; then \
      sed -i -E "s#https?://(archive|security)\.ubuntu\.com/ubuntu/?#${UBUNTU_MIRROR%/}/#g" /etc/apt/sources.list; \
    fi \
    && apt-get -o Acquire::Retries=5 update \
    && apt-get -o Acquire::Retries=5 install -y --no-install-recommends \
      bc bison build-essential ca-certificates ccache curl flex g++-multilib gcc-multilib \
      git git-lfs gnupg gperf imagemagick lib32readline-dev lib32z1-dev libdw-dev libelf-dev \
      liblz4-tool libsdl1.2-dev libssl-dev libxml2 libxml2-utils lzop pngcrush protobuf-compiler \
      python3 python3-protobuf python-is-python3 rsync schedtool squashfs-tools xsltproc zip \
      zlib1g-dev unzip lz4 openssh-client less file util-linux tzdata tini openssl \
    && rm -rf /var/lib/apt/lists/*

# The repo launcher is checked against its signature (<url>.asc) and the public key of the repo
# maintainers, kept in the repository (fingerprint 8BB9AD793E8E6153AF0F9A4416530D5E920F5C65, the one
# source.android.com gives), so a build doesn't depend on a keyserver.
ARG REPO_TOOL_URL=https://storage.googleapis.com/git-repo-downloads/repo
COPY docker/repo_maintainer_key.asc /tmp/repo_maintainer_key.asc
RUN curl -fsSL "${REPO_TOOL_URL}" -o /tmp/repo \
    && curl -fsSL "${REPO_TOOL_URL}.asc" -o /tmp/repo.asc \
    && gpg --homedir "$(mktemp -d)" --batch --dearmor < /tmp/repo_maintainer_key.asc > /tmp/repo_maintainer_key.gpg \
    && gpgv --keyring /tmp/repo_maintainer_key.gpg /tmp/repo.asc /tmp/repo \
    && install -m 755 /tmp/repo /usr/local/bin/repo \
    && rm /tmp/repo /tmp/repo.asc /tmp/repo_maintainer_key.asc /tmp/repo_maintainer_key.gpg

# Layout of the container. The paths are fixed: the user mounts volumes on them. The device configs
# are either mounted on DEVICE_CONFIGS_DIR or cloned there when the container starts.
ENV BUILD_MOUNT=/build \
    CONFS_DIR=/confs \
    DEVICE_CONFIGS_DIR=/device-configs \
    ADB_KEYS_FILE=/adb_keys \
    SIGNING_KEYS_DIR=/signing_keys \
    CUSTOM_DIR=/custom

COPY confs/ ${CONFS_DIR}/
# The scripts keep their folders (utils/, build/, docker/), which they find relative to each other.
# The build steps and the container scripts are on the PATH, to be run by name from a shell.
COPY --chmod=755 scripts/ /opt/lineage-builder/scripts/
ENV PATH="/opt/lineage-builder/scripts/build:/opt/lineage-builder/scripts/docker:${PATH}"

# tini is the main process: it passes the signals of 'docker stop' to the whole process group (-g),
# so the build stops at once instead of being killed after the timeout, and it reaps the processes
# the build leaves behind.
ENTRYPOINT ["/usr/bin/tini", "-g", "--", "/opt/lineage-builder/scripts/docker/entrypoint.sh"]
CMD ["build_lineage.sh"]
