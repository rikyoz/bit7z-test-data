#!/bin/bash
#
# Builds some of the test fixtures in this folder. The other files in this folder do not come from this script.
#
# Each fixture is a ZIP archive with only one item. The large items are larger than the smallest queue that bit7z uses
# to read a nested archive (4 MiB). Their content repeats the same byte. Thus, the ZIP archives are small.
#
# Fixtures:
#   large_nested.tar.zip     nested.tar, with first.bin and second.bin, 8 MiB each.
#   trailing_data.tar.zip    nested.tar, with italy.svg, and then 32 MiB of data that is not zero-filled. 7-Zip stops
#                            reading the item at the end of the TAR archive.
#   not_archive.zip          data.bin, 32 MiB of 'a': no format handler of 7-Zip can open it as an archive.
#   nested.xz.zip            nested.xz, with italy.svg.
#
# Requirements: GNU tar, xz, zip.
#
# Usage: ./build.sh
#
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SVG="$HERE/../../../test_filesystem/italy.svg"

missing=()
for tool in tar xz zip; do
    command -v "$tool" > /dev/null 2>&1 || missing+=( "$tool" )
done
if (( ${#missing[@]} > 0 )); then
    echo "build.sh: missing required tools: ${missing[*]}" >&2
    exit 1
fi
for payload in "$SVG"; do
    if [[ ! -f "$payload" ]]; then
        echo "build.sh: payload not found: $payload" >&2
        exit 1
    fi
done

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Fixed timestamps, owners and modes, so that each build gives the same bytes.
MTIME='2026-01-01 00:00:00'

# make_tar <output> <files...>: a TAR archive that ends with exactly two zero-filled records of 512 bytes.
make_tar() {
    local output="$1"; shift
    TZ=UTC tar --format=ustar -b 1 --owner=0 --group=0 --numeric-owner --mode=644 --mtime="$MTIME" \
        -C "$WORK" -cf "$output" "$@"
}

# make_zip <output> <file> <level>: a ZIP archive with the given file as its only item (level 0: not compressed).
make_zip() {
    TZ=UTC touch -d "$MTIME" "$WORK/$2"
    rm -f "$1"
    ( cd "$WORK" && TZ=UTC zip -q -X "-$3" "$1" "$2" )
}

MIB=$(( 1024 * 1024 ))

# repeat_byte <character> <size>: writes the character to the standard output, <size> times.
repeat_byte() {
    head -c "$2" /dev/zero | tr '\0' "$1"
}

repeat_byte '1' $(( 8 * MIB )) > "$WORK/first.bin"
repeat_byte '2' $(( 8 * MIB )) > "$WORK/second.bin"
make_tar "$WORK/nested.tar" first.bin second.bin
make_zip "$HERE/large_nested.tar.zip" nested.tar 9

cp "$SVG" "$WORK/italy.svg"
make_tar "$WORK/nested.tar" italy.svg
repeat_byte 'a' $(( 32 * MIB )) >> "$WORK/nested.tar"
make_zip "$HERE/trailing_data.tar.zip" nested.tar 9

repeat_byte 'a' $(( 32 * MIB )) > "$WORK/data.bin"
make_zip "$HERE/not_archive.zip" data.bin 9

xz -c "$SVG" > "$WORK/nested.xz"
make_zip "$HERE/nested.xz.zip" nested.xz 9
