# LineageOS Docker builder

A Docker image that builds unofficial LineageOS for a device. Start the container and it builds: it syncs the sources, applies the pinned commits and the local patches, and produces a flashable zip. If the build stops, the next start picks up where the last one left off.

The image knows nothing about any device. What a device needs (its codename, the versions it supports, the projects roomservice doesn't fetch, its patches and its pinned commits) comes from a **device configs** repository, which the container clones at start or which you mount. See [Device configs](#device-configs) for their layout. For a complete example, see [lineage-raphael-build-configs](https://github.com/Br0nie5/lineage-raphael-build-configs), the device configs of the Xiaomi Mi 9T Pro / Redmi K20 Pro.

Any LineageOS version whose manifest branch is `lineage-<version>` builds without a setting of its own (22.2 and 23.2 were built with it). Which versions a device supports is up to its device configs.

## Requirements

- An x86_64 Linux host with Docker. The Android build tools only run on x86_64.
- A build folder on a Linux filesystem (ext4 recommended) with room for a complete build: 350 GB by default. It holds the sources, the ccache and the outputs. Any folder works; a dedicated drive keeps the build off your main disk, and lets the container check its room instantly (see [What is in the build folder](#what-is-in-the-build-folder)).
- The build folder must belong to your user, not root. The build runs as its owner, so every file it writes there belongs to you:

  ```sh
  sudo chown "$(id -un):" /mnt/lineage-build
  ```

## Quick start

With Docker Compose: copy [examples/compose.yaml](examples/compose.yaml) and [examples/.env.example](examples/.env.example) into a folder of yours, and rename the second to `.env`. In it, set `BUILD_DIR` and the device configs (`DEVICE_CONFIGS_URL`): the rest is optional. Then, from that folder:

```sh
docker compose up -d       # start the build in the background
docker compose logs -f     # follow it: Ctrl-C stops only the log view
docker compose stop        # stop it: the next 'up -d' resumes it
```

Or with `docker run`:

```sh
docker run -d --name lineage-builder \
  -v /mnt/lineage-build:/build \
  -e DEVICE_CONFIGS_URL=https://github.com/<owner>/<device configs>.git \
  ghcr.io/br0nie5/lineage-docker-builder:latest
docker logs -f lineage-builder
```

On an SELinux host (Fedora, RHEL…), add `--security-opt label=disable` so the container can use the build folder.

Don't set `--user` (`user:` in compose): the container starts as root only to create a user matching the owner of the build folder, then runs the build as that user.

Closing the log view does not stop the build. `docker stop lineage-builder` does, and starting the container again resumes it.

When the build has finished, the zip is in `<build folder>/lineage-<version>/src/out/target/product/<device>/`, with `recovery.img`.

## Device configs

The device configs come from one of two places. Giving both stops the container with an error, and so does giving neither.

- **A git repository**: set `DEVICE_CONFIGS_URL` to its URL, a public `https://` one (the container has no credentials). The container fetches it again on every start, and checks out `DEVICE_CONFIGS_REF`: a tag, a branch or a commit hash, tried in that order. Without `DEVICE_CONFIGS_REF`, it uses the default branch. A tag or a commit hash pins the device configs, so the next build uses the same ones.
- **A folder you mount on `/device-configs`**, such as your local clone, to try changes before you commit them. It is used as it is.

  ```yaml
  volumes:
    - ../my-device-configs:/device-configs:ro
  ```

A device configs repository holds these files. Only the version files are required:

```text
confs/defaults.conf                                       DEVICE, and any setting of the builder to override
confs/versions/lineage-<version>.conf                     one per version the device supports, even empty
manifests/lineage-<version>/*.xml                         local manifests: the projects roomservice doesn't fetch
patches/lineage-<version>/<project path>/NNNN-name.patch  patches of the source tree
pins/lineage-<version>.pins                               pinned commits
```

- `confs/`: the same `KEY=VALUE` format as the builder's [confs/](confs/). `DEVICE`, the codename `breakfast` takes, has no default in the builder. The versions a device supports are those it has a version file for, and its `LINEAGE_VERSION` in `defaults.conf` is the version built by default.
- `manifests/`: the local manifests of the version, copied into `.repo/local_manifests/` before each `repo sync`. They add the projects roomservice doesn't fetch, such as the proprietary vendor blobs of an unofficial device. `roomservice.xml` and `microg.xml` are names the build uses itself. A manifest removed from the device configs is removed from the source tree on the next start.
- `patches/` and `pins/`: see [Patches](#patches) and [Pins](#pins).

Device configs are code you run: their patches change the source tree, and their manifests choose which repositories are built. Use device configs you trust, and for the builds you sign or publish, pin them: set `DEVICE_CONFIGS_REF` to a tag or a commit you have read, never a branch that can change under you. A malicious patch would otherwise end up in a build signed with your keys.

A successful build records which device configs it used, at the top of its snapshot (see [What is in the build folder](#what-is-in-the-build-folder)): the repository, the reference and the commit, or for a mounted folder, its commit and whether it had uncommitted changes.

## Settings

Every setting has a default in [confs/defaults.conf](confs/defaults.conf), and the layers above it override it, setting by setting. Highest priority first:

1. the environment of the container (`-e WITH_GMS=true`; with the example compose file, every line of `.env`);
2. your version file, `/custom/confs/versions/lineage-<version>.conf` (see [Your own changes](#your-own-changes));
3. the device configs: their version file, then their `confs/defaults.conf`;
4. the builder: its version file in [confs/versions/](confs/versions/) (22.2 and 23.2 have one, empty: the defaults fit them), then [confs/defaults.conf](confs/defaults.conf).

A value read from these files can hold `${NAME}`: once every layer is loaded, it is replaced by the value of the setting `NAME`, whichever layer set it. The builder's defaults use it for the per-version settings, `WORK_DIR_NAME=lineage-${LINEAGE_VERSION}` and `LINEAGE_BRANCH=lineage-${LINEAGE_VERSION}`, so a `LINEAGE_VERSION` of your `.env` moves them too. A reference to a setting that isn't set stops the container. A value of the environment is taken as it is.

What to build:

| Setting | Default | Values |
| --- | --- | --- |
| `DEVICE_CONFIGS_URL` | none | The URL of the device configs repository, unless you mount them (see [Device configs](#device-configs)) |
| `DEVICE_CONFIGS_REF` | the default branch | A tag, a branch or a commit hash of that repository |
| `LINEAGE_VERSION` | the device configs', else `23.2` | A version the device configs have a version file for |
| `WITH_GMS` | `false` | `true` to include microG and F-Droid, `false` for plain LineageOS |
| `IS_DEBUG_MODE` | `false` | `true` to trust your adb key from the first boot and apply the `DEBUG` patches (see [Debug mode](#debug-mode)) |
| `SIGN_BUILDS` | `false` | `true` to sign the build with your own keys instead of the public test keys (see [Signing](#signing)) |
| `SIGNING_KEYS_SUBJECT` | none | The subject of the certificates of the keys the build generates, e.g. `/C=FR/L=Paris/O=Me/CN=Me` (see [Signing](#signing)) |

The default `LINEAGE_VERSION` is usually the latest version the device configs support: newer device configs can move it to a newer version, which builds in a folder of its own. Set it yourself to stay on a version.

The other settings, in `confs/defaults.conf`, are the per-version settings above, the room a build needs, the `repo sync` jobs (`SYNC_JOBS`, 4) and retries (`SYNC_RETRIES`, 3: how many times a failed download of a project is tried again), the ccache size, and the source of microG. The first sync of a source tree uses at most 2 jobs, whatever `SYNC_JOBS` says: see [Troubleshooting](#troubleshooting). A setting of the environment applies to every version, the per-version ones included: with `WORK_DIR_NAME=lineage-shared` in `.env`, every version builds in the same folder.

## What is in the build folder

The build folder is `BUILD_DIR` in the example `.env`, mounted on `/build`. Each version gets a folder of its own in it, `<build folder>/lineage-<version>/`:

| Path | Content |
| --- | --- |
| `src/` | The source tree, and the build output in `src/out/` |
| `build.log` | The log of every run, with timestamps |
| `patches/` | The patches applied by the last run: the device configs' and yours, combined |
| `snapshots/*.pins` | After each successful build, the device configs it used and the exact commit of every project |
| `releases/` | After each successful build (debug builds excepted), a folder with the files of its release: the zip named for its variant, its checksum, `recovery.img` and the snapshot |
| `ccache/`, `home/`, `tmp/` | Build cache and working files |

Before starting, the container checks the build folder: it must be mounted on `/build`, on a Linux filesystem, and have room for a complete build: the free space of its filesystem, plus what the build of the version already uses, must reach `REQUIRED_BUILD_BYTES` (350 GB by default). When the free space alone is enough, the container starts at once. Otherwise it counts what the build already uses: instantly when the build folder is the root of a drive (a whole filesystem) holding only that version's folder, on ext4 or xfs; otherwise by measuring the folder, which can take a few minutes on a hard drive. With a dedicated drive, make sure it is mounted before you start: the container cannot tell it from an empty folder of your main disk.

## Your own changes

To change the device configs without forking them, mount a folder on `/custom`. It has the layout of the device configs, holds only your changes, and the build combines them with the device configs'. When the device configs are updated, you still get their changes, and yours stay in place.

```yaml
volumes:
  - ./custom:/custom:ro
```

```text
custom/
  confs/versions/lineage-23.2.conf                      your values for 23.2, or a version the device configs don't have
  manifests/lineage-23.2/<name>.xml                     a manifest added, replaced, or disabled by an empty file
  patches/lineage-23.2/<project path>/0003-my-fix.patch your patch, added
  patches/lineage-23.2/<project path>/0001-a-fix.patch  an empty file: disables the device configs' patch
  pins/lineage-23.2.pins                                your pins
```

Every folder and file in it is optional. [examples/custom/](examples/custom/) shows the layout. Changes apply the next time the container starts. Your other settings go in the environment (`.env`).

### Patches

`patches/lineage-<version>/<project path>/NNNN-name.patch`. Each one is a `git apply` diff relative to that project.

- Yours are applied with the device configs'. A file with the same path as one of theirs replaces it, and an empty file disables it.
- Patches are applied without committing, after the sources are synced, and undone before the next sync. A patch that no longer applies stops the build: update it or remove it.
- A patch whose file name contains `DEBUG` is applied only in [debug mode](#debug-mode).
- The patches each build applied are in `<build folder>/lineage-<version>/patches/`.

### Pins

`pins/lineage-<version>.pins`.

- Each line is `<project path> <commit hash>`, and `#` starts a comment. Your line for a project replaces the device configs', and `<project path> tip` unpins it.
- A pinned project is checked out at that commit, which must be on its branch. Every other project uses the tip of its branch.
- If a pinned commit is behind the tip, the log ends with a warning.
- To freeze a build that worked, copy lines from its snapshot in `<build folder>/lineage-<version>/snapshots/`.

### Other versions

A `confs/versions/lineage-<version>.conf` in your folder adds a version the device configs don't have, or overrides their values for it, setting by setting. For a version whose LineageOS branch isn't `lineage-<version>`, it sets `LINEAGE_BRANCH`.

## Debug mode

With `IS_DEBUG_MODE=true`, the build trusts your adb public key from the first boot, so `adb` works before you can confirm anything on the screen. It also applies the patches whose file name contains `DEBUG`. Mount your public key on `/adb_keys`, whatever it's called on your computer:

```yaml
volumes:
  - ~/.android/adbkey.pub:/adb_keys:ro
```

The build copies it to `adb_keys` in the device tree, next to its `device.mk`. A `DEBUG` patch of the device configs makes the device tree use it, for example with `PRODUCT_ADB_KEYS := device/<vendor>/<device>/adb_keys` in its `device.mk`.

The file may hold several keys, one per line. Use only `adbkey.pub`, never the private `adbkey`: the build refuses a private key. Don't distribute a debug build: anyone holding the matching private key can use adb on the phone.

## Signing

By default, a build is signed with the public test keys of AOSP, like every unofficial build: anyone can make a package its recovery installs without a warning, as if it were yours. That's fine for your own phone. For builds you publish, set `SIGN_BUILDS=true`, and the build is signed with keys of your own. Its recovery then installs packages signed with your keys without a word, and shows `Signature verification failed` before any other, which someone has to confirm on the phone itself. Add-ons such as Google apps still install: they bring up that warning, and you confirm it.

The builder follows LineageOS's own method: the key template of the source tree (`lineage/scripts/lineage-priv-template`), which makes `brunch` sign every app, every APEX, the package and the recovery. Your part:

1. Create an empty folder for the keys on your computer, readable only by you, outside the build folder:

   ```sh
   mkdir -m 700 ~/.android-certs
   ```

2. Mount it on `/signing_keys`, writable, and set `SIGN_BUILDS=true` and `SIGNING_KEYS_SUBJECT` (the identity written in the certificates) in `.env`:

   ```yaml
   volumes:
     - ~/.android-certs:/signing_keys
   ```

   ```sh
   SIGN_BUILDS=true
   SIGNING_KEYS_SUBJECT=/C=FR/L=Paris/O=Me/CN=Me/emailAddress=me@example.com
   ```

3. Start the build. After the sync, the build generates in the folder every key it needs and the folder lacks (about a hundred, mostly one per APEX), without a password, and never replaces a key that exists. Your keys never enter the build folder: the source tree only holds links to them.
4. **Back the folder up**, encrypted, somewhere other than this computer. If you lose it, no update of your builds can ever be installed over them again: every phone would need its data formatted. If someone copies it, they can make updates your users' recovery installs without a warning.
5. **Mount it read-only from then on** (`~/.android-certs:/signing_keys:ro`). A build runs a lot of code you didn't write (the LineageOS tree, the vendor blobs, the patches, microG's download script), and none of it needs to write your keys. When a newer LineageOS version needs a key the folder lacks (a new APEX), the build stops after the sync and names it: mount the folder writable for that one build, back it up again, and go back to read-only.

Each build then checks the keys before the sync (a key with a password stops it: the build has no one to type it), and, once built, that the package is signed with your certificate: if not, the build stops before the snapshot and the release folder. The snapshot records the SHA-256 fingerprint of the certificate, so anyone can check a release against your key.

A phone moving between builds signed with different keys (the test keys and yours, or two sets of keys) needs its data formatted: its apps were signed with the other keys. Debug builds are signed too when `SIGN_BUILDS=true`, so you can switch between debug and release builds of your keys without formatting.

The keys don't change the verified boot (`vbmeta`), whose key depends on the device and its bootloader.

## Troubleshooting

### The last line of the log

A build that stops on an error ends its log with one `[ERROR]` line, after the warnings: the step it stopped in, why when the step could tell, whether anything was compiled, and what to do. For example:

```text
[ERROR] Failed at step "repo sync": 207 project(s) could not be synced, but hardware/google/camera syncs alone: GitHub cut the parallel downloads (throttling). Nothing was compiled. Wait an hour before starting the container again, or lower SYNC_JOBS (now 4). Full log: /build/lineage-23.2/build.log
```

- *Nothing was compiled*: the build stopped before `brunch`, while getting or preparing the sources. Fix what the line says, then start the container again.
- *The compilation had started*: `brunch` failed. Look for the first `FAILED:` or `error:` above in the log. The next start resumes the compilation.
- *The build was compiled*: a check after the build failed (the signature of the package). The zip is in `out/target/product/<device>/`.

A build stopped by `docker stop` or Ctrl-C ends with a `[WARNING]` line naming the step instead: the next start resumes it. A successful build has no such line.

### `repo sync` fails with `Unable to remote fetch project`

The first sync of a source tree downloads about 100 GB, and GitHub cuts or throttles many parallel downloads of a sync that large: repo then ends with `Unable to remote fetch project …` and a list of failed projects, with no error of git. So the build:

1. uses at most 2 jobs for a first sync, and `SYNC_JOBS` for the next ones;
2. retries each failed download `SYNC_RETRIES` times;
3. if the sync still fails, runs it once more with one job, which only downloads what is missing. If that one completes, the build goes on, and the log ends with a warning that `SYNC_JOBS` may be too high for your connection;
4. if it fails too, syncs the first failed project alone, verbosely. If it syncs alone, GitHub cut the parallel downloads: wait an hour, or lower `SYNC_JOBS`. If not, the log shows git's own error (DNS, a refused download, a project that asks for credentials, a damaged local copy), with the fix when it is known.

Before the sync, the build also checks that it can reach the LineageOS manifest, so a host without network stops at once instead of after an hour of failing downloads.

### `A new version of repo (…) is available` … `The launcher is not writable`

Harmless. The `repo` launcher in the image is the one Google publishes for download, which is often a few versions behind repo itself. repo runs its own up-to-date copy, in `.repo/repo/` of the source tree, and only warns that the launcher is older.

## Shell in the build environment

```sh
docker compose run --rm lineage-builder bash
```

The shell opens in the source tree with the same settings and device configs as the build. To run the build from there, type `build_lineage.sh`. Each step is a script of its own on the `PATH` (`check_build_dir.sh`, `pins.sh check`, `patches.sh merge`, …), so you can also run one alone.

## Building the image yourself

```sh
docker build -t lineage-builder .
```

Build arguments: `UBUNTU_VERSION` (default `22.04`), `UBUNTU_MIRROR` (a closer Ubuntu package mirror, e.g. `http://fr.archive.ubuntu.com/ubuntu`) and `REPO_TOOL_URL`. In the example compose file, replace `image:` with `build: ..` to use your local build.

## Publishing the image

Pushing a git tag `1.2.3` runs the [deploy workflow](.github/workflows/deploy_image.yaml), which publishes `ghcr.io/br0nie5/lineage-docker-builder:1.2.3`. It also gets `latest` if it's the highest stable version among the git tags.

[scripts/docker/deploy_image.sh](scripts/docker/deploy_image.sh) does the same by hand, logged in to `ghcr.io`, with any tag but `latest`:

```sh
bash scripts/docker/deploy_image.sh dev
```

A version (`1.2.3`, `1.2.3-rc.1`) is published only once. Any other tag (`dev`, `issue-12-…`) is replaced by each deployment.

The [release process](docs/releasing.md) has the details. What changed in each version is in the [changelog](CHANGELOG.md).

## Contributing

Bug reports, fixes and pull requests are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md). A problem of one device belongs to its device configs.

## Licenses

- The scripts, the configuration and the documentation of this repository are under the [MIT license](LICENSE).
- A build contains the LineageOS sources (mostly Apache-2.0), the Linux kernel (GPL-2.0), the proprietary files of the device, which belong to their makers, and with `WITH_GMS=true`, microG (Apache-2.0) and F-Droid (GPL-3.0).

## Disclaimer

These are unofficial builds, not affiliated with or endorsed by LineageOS or Google. Flashing one is at your own risk.
