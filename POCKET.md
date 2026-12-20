# Pocket v1.0.4

From the fork checkout on an Apple silicon Mac with full Xcode selected
(iOS and Simulator SDKs), Python 3, authenticated `gh`, network access and
an absolute, writable `TMPDIR`:

```sh
git submodule update --init -- upstream/libtailscale
scripts/pocket-release.sh
```

Use a clean pinned libtailscale checkout and paths without spaces for the
Go build and cache. The script uses the verified Go toolchain in `sources.lock`
and rebuilds only CTailscale (tailscale.com v1.106.7), unsigned. No Rust,
CMake or other submodule checkout is needed. Match Xcode, SDKs and Python/zlib
for byte comparisons. `HEELER_NATIVES_BUILD_DIR` and `HEELER_NATIVES_CACHE_DIR`
override the usual `build/` and user cache directories.

The script checks the pinned SHA-256 of each download from
[Ylarod v1.0.3](https://github.com/Ylarod/heeler-overlay-natives/releases/tag/v1.0.3)
before extraction. It retains the original CZeroTier and CEasyTier zips even
if local compression differs. Notices include new CTailscale licences, separate
build provenance and corrected EasyTier source links; licence texts are intact.

This replaces `build/Artifacts` and `build/dist/v1.0.4`. `scripts/package.sh`
runs `verify.sh`; the final distribution includes the fork `Package.swift`,
SwiftPM checksums, four zips and `SHA256SUMS`. Use that generated manifest for
the fork tag and those exact assets for any manual publication. Do not use
upstream `scripts/release.sh`. Both workflows are manual checks only; neither
the script nor the workflows commit, tag, push or publish.
