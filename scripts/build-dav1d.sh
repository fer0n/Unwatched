#!/bin/zsh
# Builds dav1d (VideoLAN's AV1 decoder) from its upstream sources into a static
# dav1d.xcframework for UnwatchedStereoPipeline, and zips it for a GitHub release.
#
#   scripts/build-dav1d.sh
#
# Output: build/dav1d/dav1d.xcframework.zip and its SwiftPM checksum. Upload the zip as
# the asset of a release tagged dav1d-<version>, then put the URL and checksum into
# Packages/UnwatchedStereoPipeline/Package.swift.
#
# Needs Xcode with the visionOS SDKs and python3. Meson and Ninja are installed at
# pinned versions into a virtualenv inside the build folder, not system-wide.
set -euo pipefail

DAV1D_VERSION="1.5.4"
DAV1D_REPO="https://code.videolan.org/videolan/dav1d.git"
MESON_VERSION="1.8.2"
NINJA_VERSION="1.11.1.4"

# Slices: name, SDK, clang target. arm64 only: no Intel Vision Pro, and the Mac slice is
# for `swift test` on Apple silicon.
SLICES=(
    "xros xros arm64-apple-xros26.0"
    "xrsimulator xrsimulator arm64-apple-xros26.0-simulator"
    "macos macosx arm64-apple-macos15.0"
)

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="${ROOT}/build/dav1d"
SRC="${BUILD}/src"
OUT="${BUILD}/dav1d.xcframework"

rm -rf "${BUILD}/slices" "${OUT}" "${OUT}.zip"
mkdir -p "${BUILD}"

if [[ ! -x "${BUILD}/venv/bin/meson" ]]; then
    python3 -m venv "${BUILD}/venv"
    "${BUILD}/venv/bin/pip" install --quiet "meson==${MESON_VERSION}" "ninja==${NINJA_VERSION}"
fi
export PATH="${BUILD}/venv/bin:${PATH}"

if [[ ! -d "${SRC}" ]]; then
    git -c advice.detachedHead=false clone --quiet --depth 1 --branch "${DAV1D_VERSION}" "${DAV1D_REPO}" "${SRC}"
fi
COMMIT="$(git -C "${SRC}" rev-parse HEAD)"

# Static archives without timestamps, so a rebuild of the same sources gives the same bytes.
export ZERO_AR_DATE=1

LIBRARIES=()
for slice in "${SLICES[@]}"; do
    read -r NAME SDK TARGET <<< "${slice}"
    SDK_PATH="$(xcrun --sdk "${SDK}" --show-sdk-path)"
    WORK="${BUILD}/slices/${NAME}"
    mkdir -p "${WORK}"
    cat > "${WORK}/cross.txt" <<EOF
[binaries]
c = 'clang'
ar = 'ar'
strip = 'strip'

[built-in options]
c_args = ['-target', '${TARGET}', '-isysroot', '${SDK_PATH}', '-fno-common']
c_link_args = ['-target', '${TARGET}', '-isysroot', '${SDK_PATH}']

[host_machine]
system = 'darwin'
cpu_family = 'aarch64'
cpu = 'aarch64'
endian = 'little'
EOF
    meson setup "${WORK}/build" "${SRC}" --cross-file "${WORK}/cross.txt" \
        --prefix "${WORK}/install" --buildtype release --default-library static \
        -Denable_tools=false -Denable_examples=false -Denable_tests=false > "${WORK}/meson.log"
    ninja -C "${WORK}/build" install > "${WORK}/ninja.log"

    # Swift imports the headers as module `dav1d`.
    cat > "${WORK}/install/include/module.modulemap" <<EOF
module dav1d [system] {
    header "dav1d/dav1d.h"
    export *
}
EOF
    LIBRARIES+=(-library "${WORK}/install/lib/libdav1d.a" -headers "${WORK}/install/include")
done

xcodebuild -create-xcframework "${LIBRARIES[@]}" -output "${OUT}" > /dev/null
cp "${SRC}/COPYING" "${OUT}/COPYING"
# Same sources, same zip, same checksum: xcodebuild lists the slices in a random order, and
# the zip records timestamps.
python3 - "${OUT}/Info.plist" <<'PY'
import plistlib, sys
with open(sys.argv[1], "rb") as file:
    info = plistlib.load(file)
info["AvailableLibraries"].sort(key=lambda library: library["LibraryIdentifier"])
with open(sys.argv[1], "wb") as file:
    plistlib.dump(info, file)
PY
find "${OUT}" -exec env TZ=UTC touch -h -t 200001010000 {} +
(cd "${BUILD}" && ditto -c -k --norsrc --keepParent dav1d.xcframework dav1d.xcframework.zip)

echo "dav1d ${DAV1D_VERSION} (${COMMIT})"
echo "zip:      ${OUT}.zip"
echo "checksum: $(shasum -a 256 "${OUT}.zip" | cut -d" " -f1)"
