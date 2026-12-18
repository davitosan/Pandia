---
name: release
description: Cut a Pandia release (version-bump PR, then a v* tag after the user merges it). Use when the user asks for a release, a version bump, or to publish to CurseForge.
---

# Pandia release

All five addons share one version number.

1. On a `chore/release-x.y.z` branch from an up-to-date `main`, bump `## Version:` in every `Pandia*/*.toc` and add a section to each `CHANGELOG.md`. An addon with no changes gets "No changes in this addon; version matches the other Pandia addons." Open the PR.
2. Wait for the user to merge it; never merge it yourself. Tag only when the user asks for the release.
3. Tag `main`: `git checkout main && git pull && git tag vX.Y.Z && git push origin vX.Y.Z`.
4. Check the **release** workflow run: the CurseForge upload step for each addon, and that the GitHub Release has all five zips.

The repo is public: no session links, thread links or "requested by" lines in the PR, tag or release notes. Packaging details are in `docs/CURSEFORGE.md`.
