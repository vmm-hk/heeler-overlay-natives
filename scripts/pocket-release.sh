#!/bin/bash
# Assemble Pocket v1.0.4 locally. No commits, tags, pushes, or uploads.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"
source "${ROOT_DIR}/scripts/lib/tailscale.sh"
cd "${ROOT_DIR}"

repo=https://github.com/vmm-hk/heeler-overlay-natives
tag=v1.0.4
upstream=Ylarod/heeler-overlay-natives
base=v1.0.3
easy=220cc8f71bd3d2c686c70370bebdd3e67dd5c6a69fdb00103b0b71d11087b551
zero=867099e8e59a8a0a0abdcf76ce285eb6840590e2ab7d214c7019f249cbd798bb
notices=9a27816a9f0a73fc6c3d70b60dad5be01bc08ab62ebc1617158213cd34e00a3a

require_commands git gh curl shasum tar unzip xcodebuild xcrun swift python3
[[ "$(uname -s)-$(uname -m)" == Darwin-arm64 ]] || die 'use an Apple silicon Mac'
[[ "${TMPDIR:-}" == /* ]] || die 'set TMPDIR to an absolute path'
[[ -z "${HEELER_NATIVES_SIGNING_IDENTITY:-}" ]] || die 'Pocket packages are unsigned'
[[ "${TAILSCALE_MODULE_VERSION}" == v1.106.7 ]] || die 'expected tailscale.com v1.106.7'
verify_licence_texts
sub=upstream/libtailscale
check_gitlink "${ROOT_DIR}" "${sub}" "${LIBTAILSCALE_COMMIT}"
url="$(git config --file .gitmodules "submodule.${sub}.url")"
[[ "${url%.git}" == "${LIBTAILSCALE_REPO}" ]] || die 'unexpected libtailscale repository'
[[ "$(git -C "${sub}" rev-parse HEAD)" == "${LIBTAILSCALE_COMMIT}" ]] || die 'wrong libtailscale HEAD'
changes="$(git -C "${sub}" status --porcelain --untracked-files=all --ignore-submodules=none)"
[[ -z "${changes}" ]] || die 'dirty libtailscale submodule'

scratch="$(mktemp -d "${TMPDIR%/}/pocket-release.XXXXXX")"
trap 'rm -rf "${scratch}"' EXIT
download_asset() {
    local name="$1" hash="$2"
    mkdir "${scratch}/${name}"
    gh release download "${base}" --repo "${upstream}" --pattern "${name}.zip" --dir "${scratch}/${name}"
    verify_file "${name}.zip" "${scratch}/${name}/${name}.zip" "${hash}"
}
download_asset CEasyTier.xcframework "${easy}"
download_asset CZeroTier.xcframework "${zero}"
download_asset Notices "${notices}"

stage="${scratch}/tailscale"
assembly="${scratch}/Artifacts"
mkdir "${stage}" "${assembly}"
FORCE=1 build_tailscale "${stage}"
for name in CEasyTier.xcframework CZeroTier.xcframework Notices; do
    mkdir "${scratch}/${name}/unpacked"
    unzip -q "${scratch}/${name}/${name}.zip" -d "${scratch}/${name}/unpacked"
    cp -R "${scratch}/${name}/unpacked/${name}" "${assembly}/"
done
cp -R "${stage}/CTailscale.xcframework" "${assembly}/"
cp "${stage}/Notices/"* "${assembly}/Notices/"

# Preserve both upstream product sections and everything after the source paragraph verbatim.
python3 -I - "${scratch}" "${repo}/tree/${tag}" "https://github.com/${upstream}/tree/${base}" \
    "$(apple_toolchain_fingerprint)" "${DEPLOYMENT_TARGET}" "${REMAPPED_WORK_DIR}" <<'PY'
from pathlib import Path
import sys

_, scratch, fork, upstream, tools, target, remap = sys.argv
root = Path(scratch)
out = root / 'Artifacts'
original = (root / 'Notices/unpacked/PROVENANCE.md').read_bytes()
env = original[original.index(b'- Xcode:'):original.index(b'## CTailscale\n')]
products = original[original.index(b'## CZeroTier\n'):]
new = (root / 'tailscale/provenance.md').read_bytes()
header = f'''# Overlay native artifact provenance

## Build environment: CTailscale

- Source: {fork} (including pinned submodule)
- Build command: scripts/pocket-release.sh
- Deployment target: iOS {target}
- Configuration: Release, static library, arm64 device and arm64 Simulator, unsigned
- Reproducibility: ZERO_AR_DATE=1; work directory remapped to {remap}

{tools}

## Build environment: CZeroTier and CEasyTier

Original XCFramework zips and notices from {upstream} (with submodules).
Only the EasyTier corresponding-source reference has been updated.

'''
(out / 'PROVENANCE.md').write_bytes(header.encode() + env + new + b'\n' + products)

notice = out / 'Notices/EasyTier-LGPL-3.0.txt'
text = notice.read_bytes()
start = text.index(b'Corresponding source. CEasyTier is built and published by')
end = text.index(b'- EasyTier: https://github.com/EasyTier/EasyTier', start)
paragraph = f'''Corresponding source. CEasyTier.xcframework.zip is redistributed unchanged
from {upstream}.
The same CEasyTier sources are also available at
{fork}.
Check out either tag with its git submodules to rebuild CEasyTier:
'''
notice.write_bytes(text[:start] + paragraph.encode() + text[end:])
PY

(
    cd "${assembly}"
    find ./* -type f ! -name SHA256SUMS | sed 's|^\./||' | LC_ALL=C sort \
        | tr '\n' '\0' | xargs -0 shasum -a 256 > SHA256SUMS
)
rm -f "${BUILD_DIR}/Artifacts.fingerprint"
rm -rf "${BUILD_DIR:?}/Artifacts"
mv "${assembly}" "${BUILD_DIR}/Artifacts"
HEELER_NATIVES_REPOSITORY="${repo}" scripts/package.sh "${tag}"

# Different zlib versions may compress the same verified tree differently.
dist="${BUILD_DIR}/dist/${tag}"
keep_original() {
    local name="$1" expected="$2" packed file
    file="${dist}/${name}.zip"
    packed="$(sha256_of "${file}")"
    if [[ "${packed}" != "${expected}" ]]; then
        log "Restoring upstream ${name}.zip and its SwiftPM checksum"
        cp "${scratch}/${name}/${name}.zip" "${file}"
        [[ "$(swift package compute-checksum "${file}")" == "${expected}" ]] || die "bad SwiftPM checksum: ${name}"
        sed -i '' "s/${packed}/${expected}/g" "${dist}/checksums.txt" "${dist}/Package.swift"
    fi
    verify_file "${name}.zip" "${file}" "${expected}"
    grep -Fxq "${expected}  ${name}.zip" "${dist}/checksums.txt" || die "bad checksums.txt: ${name}"
    grep -Fq "checksum: \"${expected}\"" "${dist}/Package.swift" || die "bad manifest: ${name}"
}
keep_original CZeroTier.xcframework "${zero}"
keep_original CEasyTier.xcframework "${easy}"
(
    cd "${dist}"
    shasum -a 256 CTailscale.xcframework.zip CZeroTier.xcframework.zip CEasyTier.xcframework.zip \
        Notices.zip Package.swift > SHA256SUMS
    shasum -a 256 -c checksums.txt SHA256SUMS
)
log "Final Pocket package: ${dist}"
cat "${dist}/checksums.txt"
