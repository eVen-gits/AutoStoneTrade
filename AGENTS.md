# Agent instructions

## Releases

AutoStoneTrade is released by pushing a `v*` tag. The release workflow
(`.github/workflows/release.yml`) runs the Lua checks and tests, builds the addon
zip, and attaches it to a GitHub release. It also uploads to CurseForge when
`## X-Curse-Project-ID` is set in `AutoStoneTrade/AutoStoneTrade.toc`, with the
`CF_API_KEY` repository secret as the upload token.

Each merged change that players notice must:

1. Bump `## Version` in `AutoStoneTrade/AutoStoneTrade.toc`. Use the next
   version: a fix is a patch, a new feature or behaviour is a minor.
2. Add a dated entry for that version at the top of `CHANGES.md`, in the same
   style as the entries below it. The packager reads this file as the changelog.
3. After the change is merged to `main`, push a tag named `v` plus the new
   version (for example `v1.0.1`) pointing at that merge commit. Never tag before
   the merge, and never tag a version whose TOC version or `CHANGES.md` entry is
   missing or different.

Changes players do not notice (tests, CI, documentation, packaging config) get no
version bump and no tag.
