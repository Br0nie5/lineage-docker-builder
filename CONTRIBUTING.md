# Contributing

Thanks for your interest in this builder. Bug reports, fixes and pull requests are welcome.

## Before you start

- **A problem?** Search the existing issues, then use the [issue form](https://github.com/Br0nie5/lineage-docker-builder/issues/new/choose) for a problem of the image, the container or the build steps. A problem of one device (a patch, a pin, something that doesn't work on the phone) belongs to its device configs.
- **A vulnerability?** Do not open a public issue: [report it privately](https://github.com/Br0nie5/lineage-docker-builder/security/advisories/new). Only the maintainer sees the report.
- **A change that is not trivial?** Open an issue first, so we agree on the approach before you write it.
- **A bug of LineageOS itself**, that official devices have too, belongs to [LineageOS](https://wiki.lineageos.org/how-to/bugreport/), not here.

Then read the [README](README.md): how the image runs, the device configs, the settings, the patches and the pins.

## Workflow

1. Fork the repository and create a branch.
2. Make your change.
3. Check it:
   - the checks the CI runs too (it needs `shellcheck` and `bats`):

     ```bash
     for script in scripts/*/*.sh; do bash -n "$script"; done
     shellcheck -x --severity=warning scripts/*/*.sh
     bats --recursive tests
     ```

   - a change of a script comes with its tests, in `tests/`, next to those of the same script (see [Tests](#tests));
   - a change of the Dockerfile or of the build steps is tested with a real build: build the image (`docker build -t lineage-builder .`), run it with `build: ..` in `examples/compose.yaml`, and say in the pull request which device configs and LineageOS version you built.
4. Update the documentation (`README.md`, `docs/`), and add an entry to `CHANGELOG.md` under `[Unreleased]` for anything a user can notice. Start it with `**Breaking:**` when an existing setup or existing device configs have something to change, and say what.
5. Open a pull request and fill in its template. Its title is a Conventional Commit, like the commits of the repository: `type(scope): summary` (`fix(manifests): keep roomservice.xml`).

## Conventions

### Tests

- The tests are [bats](https://bats-core.readthedocs.io/) files, in `tests/`, in the folders of `scripts/` (`tests/build/patches.bats` tests `scripts/build/patches.sh`). Their shared helpers are in `tests/test_helper.bash`.
- A test works in its own `$BATS_TEST_TMPDIR`, which bats removes after it: the script runs for real there (files, git). The commands that look at the system or the network (`mountpoint`, `df`, `findmnt`, `du`, `repo`) are replaced with `stub_command`, and a git repository to clone is a local one. A test never touches anything outside its temporary folder, and never reaches the network.
- Its name is a sentence starting with `Should`, and its data is invented (`device/acme/phone`), never a real project used for something it is not.

### Scripts

- They are Bash, in `scripts/utils/` (sourced by every script), `scripts/build/` (the build steps) and `scripts/docker/` (the container and the image). Each one starts with the `Init Script` section of the others, which sources `utils/init_script.sh`: strict mode, `log`, `error_exit`, `require`.
- A setting is read from the environment, has its default in `confs/defaults.conf` (or none, when the device configs or the user must choose it), and is checked with `require` by each script that uses it.
- The builder knows no device: what belongs to a device goes in its device configs.
- A path below the folder of a version in the build folder is defined in `scripts/build/work_paths.sh`, and nowhere else.
- A function has a comment above it that says what it does, with a `# Usage:` line. A comment inside the code says why, never what.
