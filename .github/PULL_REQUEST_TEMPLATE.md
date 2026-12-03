<!--
  Thanks for contributing!

  Title: a Conventional Commit, like the commits of the repository: `type(scope): summary`
  (`fix(manifests): keep roomservice.xml`).
  Anything non-trivial is easier to merge when an issue agreed on the approach first: see CONTRIBUTING.md.
-->

## Description

<!-- What does this change, and why? Describe the behaviour, not the diff. -->

## Related issue

<!-- `Closes #123` closes the issue when the pull request is merged. Write "None" when there is none. -->

Closes #

## Type of change

<!-- Put an `x` in every box that applies. -->

- [ ] ✨ New feature
- [ ] 🐛 Bug fix
- [ ] 💥 Breaking change (an existing setup or existing device configs have something to change when upgrading)
- [ ] 🧹 Refactor (no change of behaviour)
- [ ] 📝 Documentation
- [ ] 🔧 Build, CI or tooling

## How it was tested

<!-- What you ran: the scripts on test folders, an image built from this branch, a full build. -->

- Device configs and LineageOS version built: <!-- <repository> at <reference>, 23.2 / not built -->
- Variant: <!-- WITH_GMS=true / false -->

## Breaking changes

<!-- What a user or device configs have to change when upgrading (a setting, a volume, the layout of the device configs…). Delete this section otherwise. -->

## Checklist

- [ ] `bash -n`, `shellcheck -x --severity=warning scripts/*/*.sh` and `bats --recursive tests` pass
- [ ] A changed script has its tests in `tests/`
- [ ] A change of the Dockerfile or of the build steps was tested with a real build
- [ ] The documentation is up to date (`README.md`, `docs/`)
- [ ] `CHANGELOG.md` has an entry under `[Unreleased]` for anything a user can notice
- [ ] The pull request holds this change only
