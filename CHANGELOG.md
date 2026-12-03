# Changelog

All notable changes to the builder image are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.0.0] - 2026-12-03

### Added

- A Docker image, `ghcr.io/br0nie5/lineage-docker-builder`, that builds unofficial LineageOS (22.2 and 23.2 tested, any version whose branch is `lineage-<version>`) as soon as the container starts, and resumes an interrupted build.
- Device configs, which describe the device to build: its codename, the versions it supports, its local manifests (the projects roomservice doesn't fetch), its patches and its pinned commits. The container clones their repository on every start (`DEVICE_CONFIGS_URL`), at a tag, a branch or a commit (`DEVICE_CONFIGS_REF`), or uses the folder mounted on `/device-configs`.
- Settings in layers, each overriding the one below, setting by setting: the builder's (`confs/defaults.conf`, then its version files), the device configs' (`confs/defaults.conf`, then their version files), the version files of `/custom`, and the environment of the container, which applies to every version. A value of the files can reference another setting, `${NAME}`: the per-version settings default to `WORK_DIR_NAME=lineage-${LINEAGE_VERSION}` and `LINEAGE_BRANCH=lineage-${LINEAGE_VERSION}`.
- A build folder, `BUILD_DIR` in the example `.env`, mounted on `/build`: a folder of the main disk or the root of a dedicated drive. Checks before starting: it must be mounted, on a Linux filesystem, with room for a complete build: its free space plus what the build of the version already uses must reach `REQUIRED_BUILD_BYTES` (350 GB by default). The build runs as the owner of the build folder.
- Patches and pins of the device configs, both optional, with a warning at the end of the log when a pinned project falls behind its branch.
- A `/custom` volume with the layout of the device configs, for your own changes on top of theirs: add, replace or disable (an empty file) a patch or a local manifest, pin or unpin a project (`tip`), change the settings of a version or add one.
- Debug mode: trusts the adb public key mounted on `/adb_keys` from the first boot, and applies the `DEBUG` patches.
- Signing with your own keys, `SIGN_BUILDS=true` (off by default): the build uses LineageOS's key template, so `brunch` signs the apps, the APEXes, the package and the recovery with the keys of the folder mounted on `/signing_keys`. The keys the folder lacks are generated there, with `SIGNING_KEYS_SUBJECT` in their certificates, and an existing key is never replaced. The keys are checked before the sync (no password), the package's certificate after the build, and the snapshot records its SHA-256 fingerprint.
- A snapshot after each successful build, in the `.pins` format, named after the build's zip (`-microg` added for microG), ready to attach to its release: the device configs it used (repository, reference and commit, or the commit of the mounted folder and whether it had uncommitted changes), the keys that signed it, its patches, and the exact commit of every project.
- The log of a successful build ends with the ccache statistics of that build alone.
- After each successful build, a folder in `releases/` holds the files of its release, ready to attach: the zip named for its variant (`-microg` for microG), its checksum, `recovery.img` and the snapshot. Its name ends with the time of the build, so several builds a day keep their own folder.
- A switch of `WITH_GMS`, `IS_DEBUG_MODE` or `SIGN_BUILDS` on the same tree removes the files the previous build installed (`m installclean`), so a plain build never keeps microG's apps, a release build the debug adb keys, nor a build files signed with the other keys. A switch from `WITH_GMS=true` to `false` also removes microG's project from the source tree.
- `docker stop` stops the build at once (the image runs under `tini`), and the log always keeps its last lines, the error that stopped a build included.
- A sync that copes with GitHub: the first sync of a source tree (about 100 GB) uses at most 2 jobs, whatever `SYNC_JOBS` says, and every failed download is retried `SYNC_RETRIES` times (default `3`). Before the sync, the build checks that the LineageOS manifest can be reached, so a host without network stops at once. A failed sync runs once more with one job, which only downloads what is missing: if that one completes, the build goes on, and the log ends with a warning that `SYNC_JOBS` may be too high for the connection. If it fails too, the first failed project is synced alone, and the log says whether GitHub cut the parallel downloads or which error of git stopped it, with the fix when it is known.
- A build that stops on an error ends its log with one `[ERROR]` line: the step it stopped in, why when the step can tell, whether anything was compiled, and what to do. A build stopped by `docker stop` ends with a `[WARNING]` line naming the step. Every line of the log, repo's included, has its timestamp and comes in the order it was printed.
- A troubleshooting section in the README.
- The `repo` tool is checked against the signature of its maintainers when the image is built.

[unreleased]: https://github.com/Br0nie5/lineage-docker-builder/compare/1.0.0...HEAD
[1.0.0]: https://github.com/Br0nie5/lineage-docker-builder/tree/1.0.0
