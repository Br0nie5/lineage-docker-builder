# Releasing

For the maintainer. The repository publishes the builder image, versioned `1.2.3` (Semantic Versioning), on `ghcr.io/br0nie5/lineage-docker-builder`, with its changes in `CHANGELOG.md`. A new version is released when the scripts, the settings of the builder or the Dockerfile change. The builds for a device are released by its device configs, which name the image version that built them.

A change of the layout of the device configs, or of a setting they use, is a breaking change: it takes a new major version, and its `CHANGELOG.md` entry starts with `**Breaking:**` and says what device configs have to change.

## Releasing the image

1. In `CHANGELOG.md`, rename `## [Unreleased]` to `## [1.2.3] - YYYY-MM-DD`, add an empty `## [Unreleased]` above it, and update the links at the bottom:

   ```markdown
   [unreleased]: https://github.com/Br0nie5/lineage-docker-builder/compare/1.2.3...HEAD
   [1.2.3]: https://github.com/Br0nie5/lineage-docker-builder/compare/1.2.2...1.2.3
   ```

   For the first version, `[1.0.0]` links to `https://github.com/Br0nie5/lineage-docker-builder/tree/1.0.0`.
2. Commit (`chore(release): 1.2.3`), then tag and push from the Mac:

   ```sh
   git tag 1.2.3
   git push origin main 1.2.3
   ```

3. The [deploy workflow](../.github/workflows/deploy_image.yaml) publishes `ghcr.io/br0nie5/lineage-docker-builder:1.2.3`, and `latest` when it is the highest stable version. Check its run in the Actions tab.
