#!/bin/bash
#
# Builds the AppImage test fixtures in this folder.
#
# The fixtures use our own runtime stub (runtime_stub.cpp) in place of a real AppImage runtime.
# A real runtime contains third-party code (e.g., a static libfuse3), which this repository cannot include.
# For format detection, only the file layout is important: the ELF header with the AppImage magic
# and the position of the payload. The stub gives the same layout as a real runtime.
#
# Fixtures:
#   type2_zstd.AppImage    appimagetool with its default arguments (zstd).
#   type2_gzip.AppImage    mksquashfs with the arguments of appimagetool for gzip.
#   type2_xz.AppImage      mksquashfs with the arguments of appimagetool for xz.
#   type2_stored.AppImage  as type2_gzip, but no block is compressed (the superblock records gzip,
#                          so that 7-Zip versions before 24.05, which do not support zstd, can open it).
#   type1.AppImage         ISO 9660 image with Rock Ridge, with the stub in the system area.
#
# The current appimagetool contains a mksquashfs that supports only zstd.
# Thus, the gzip, xz, and stored fixtures use the mksquashfs of the system,
# and then write the runtime at the start of the file, like appimagetool does.
#
# Requirements (Linux x86_64): g++, mksquashfs and unsquashfs (squashfs-tools 4.4 or newer),
# xorriso, rsvg-convert (librsvg), and appimagetool (https://github.com/AppImage/appimagetool).
#
# Usage: APPIMAGETOOL=/path/to/appimagetool-x86_64.AppImage ./build.sh
#
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PAYLOAD="$HERE/../../../test_filesystem/italy.svg"
APPIMAGETOOL="${APPIMAGETOOL:-appimagetool}"

# ---------- Prerequisites ----------
# Stop before the build if a tool or the payload is missing, with a message that tells what to install.
missing=()
for tool in g++ strip mksquashfs unsquashfs xorriso osirrox rsvg-convert "$APPIMAGETOOL"; do
    command -v "$tool" > /dev/null 2>&1 || missing+=( "$tool" )
done
if (( ${#missing[@]} > 0 )); then
    echo "build.sh: missing required tools: ${missing[*]}" >&2
    echo "build.sh: if appimagetool is not in PATH, set APPIMAGETOOL to its path." >&2
    exit 1
fi
if [[ ! -f "$PAYLOAD" ]]; then
    echo "build.sh: payload not found: $PAYLOAD" >&2
    exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# ---------- Runtime stubs ----------
g++ -std=c++17 -Os -Wall -Wextra -Werror -nostdlib -static -no-pie -fno-exceptions -fno-rtti \
    -fno-asynchronous-unwind-tables -Wl,--build-id=none -Wl,-z,noseparate-code \
    -o "$WORK/runtime_stub" "$HERE/runtime_stub.cpp"
strip -s "$WORK/runtime_stub"
cp "$WORK/runtime_stub" "$WORK/runtime_type2"
printf 'AI\002' | dd of="$WORK/runtime_type2" bs=1 seek=8 conv=notrunc status=none
cp "$WORK/runtime_stub" "$WORK/runtime_type1"
printf 'AI\001' | dd of="$WORK/runtime_type1" bs=1 seek=8 conv=notrunc status=none

# ---------- AppDir ----------
APPDIR="$WORK/AppDir"
mkdir "$APPDIR"
cp -p "$PAYLOAD" "$APPDIR/italy.svg"
cat > "$APPDIR/AppRun" <<'EOF'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"
exec cat "$HERE/italy.svg"
EOF
chmod 755 "$APPDIR/AppRun"
cat > "$APPDIR/italy.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Italy
Comment=bit7z test AppImage
Exec=AppRun
Icon=italy
Categories=Utility;
Terminal=true
EOF
# appimagetool needs a PNG or XPM icon to create .DirIcon: we render the payload as a square 256x256 PNG.
# The flag has a 3:2 aspect ratio, so it is 256x171 with transparent bands (approximately 43 pixels) above and below.
rsvg-convert --format png --width 256 --keep-aspect-ratio --page-width 256 --page-height 256 --top 43 \
    --output "$APPDIR/italy.png" "$APPDIR/italy.svg"
ln -s italy.png "$APPDIR/.DirIcon"
touch -h -r "$APPDIR/italy.svg" \
    "$APPDIR/AppRun" "$APPDIR/italy.desktop" "$APPDIR/italy.png" "$APPDIR/.DirIcon" "$APPDIR"

# ---------- Type 2 ----------
OFFSET=$(stat -c %s "$WORK/runtime_type2")
APPIMAGE_EXTRACT_AND_RUN=1 ARCH=x86_64 "$APPIMAGETOOL" -n --runtime-file "$WORK/runtime_type2" \
    "$APPDIR" "$HERE/type2_zstd.AppImage" > "$WORK/appimagetool.log" 2>&1 \
    || { cat "$WORK/appimagetool.log"; exit 1; }

build_type2() {  # name, mksquashfs options...
    local name="$1"
    shift
    rm -f "$HERE/$name"
    mksquashfs "$APPDIR" "$HERE/$name" -offset "$OFFSET" "$@" -root-owned -noappend -mkfs-time 0 -quiet -no-progress
    dd if="$WORK/runtime_type2" of="$HERE/$name" conv=notrunc status=none
}
build_type2 type2_gzip.AppImage -comp gzip
build_type2 type2_xz.AppImage -comp xz -Xdict-size 100% -b 16384
build_type2 type2_stored.AppImage -comp gzip -noI -noD -noF -noX

# ---------- Type 1 ----------
rm -f "$HERE/type1.AppImage"
xorriso -as mkisofs -quiet -R -no-pad -V Italy -G "$WORK/runtime_type1" -o "$HERE/type1.AppImage" "$APPDIR"

# ---------- Checks ----------
for name in type2_zstd type2_gzip type2_xz type2_stored; do
    rm -rf "$WORK/check"
    unsquashfs -q -o "$OFFSET" -d "$WORK/check" "$HERE/$name.AppImage" > /dev/null
    cmp "$WORK/check/italy.svg" "$PAYLOAD"
done
rm -rf "$WORK/check"
osirrox -indev "$HERE/type1.AppImage" -extract / "$WORK/check" > /dev/null 2>&1
cmp "$WORK/check/italy.svg" "$PAYLOAD"
cmp -n "$(stat -c %s "$WORK/runtime_type1")" "$WORK/runtime_type1" "$HERE/type1.AppImage"

ls -l "$HERE"/*.AppImage
