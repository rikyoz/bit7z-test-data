#!/bin/bash
#
# Builds the corrupted_nested*.zip test fixtures in this folder.
#
# Each fixture is a ZIP archive that stores, uncompressed, another archive as its only item. The bytes of the item are
# changed after the creation of the ZIP archive. Thus, the CRC of the item is wrong, and the ZIP archive fails with a
# CRC error, but only at the end of the item.
#
# Fixtures:
#   corrupted_nested.gz.zip       nested.gz, three copies of clouds.jpg, with 64 KiB overwritten near its start.
#                                 The GZip archive is also corrupted. It fails with a data error soon after the
#                                 overwritten bytes. A program that reads the GZip archive from the ZIP one, without
#                                 extracting it first, finds the data error before the CRC error. For this, the GZip
#                                 archive must be larger than the input buffer of 7-Zip's Deflate decoder (1 MiB).
#                                 Deflate cannot shrink it much: JPEG data is already compressed, and the copies are
#                                 farther apart than the Deflate window (32 KiB).
#   corrupted_nested.tar.zip      nested.tar, with clouds.jpg. One byte in the content of clouds.jpg is changed.
#                                 The TAR archive is valid, because TAR has no checksum of the content.
#   corrupted_nested_end.tar.zip  The same nested.tar, but the changed byte is in the last of the two zero-filled
#                                 records at the end. The TAR archive is valid. 7-Zip handles this record as data
#                                 after the end of the archive, and does not read the item up to its end.
#   corrupted_nested.swf.zip      valid.swf, with the byte in its middle changed. This byte is in the data of a tag.
#                                 Thus, the SWF file is valid.
#
# Requirements: gzip, GNU tar, zip.
#
# Usage: ./build.sh
#
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLOUDS="$HERE/../../../test_filesystem/folder/clouds.jpg"
SWF="$HERE/../../detection/valid/valid.swf"

missing=()
for tool in gzip tar zip; do
    command -v "$tool" > /dev/null 2>&1 || missing+=( "$tool" )
done
if (( ${#missing[@]} > 0 )); then
    echo "build.sh: missing required tools: ${missing[*]}" >&2
    exit 1
fi
for payload in "$CLOUDS" "$SWF"; do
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

# corrupt_byte <zip> <offset>: inverts the bits of a byte of the ZIP archive's only item.
# The data of the item follows the local file header: 30 bytes and the name of the item, without extra fields.
corrupt_byte() {
    local name_size offset byte
    name_size="$(od -An -tu2 -j26 -N2 "$1" | tr -d ' ')"
    offset=$(( 30 + name_size + $2 ))
    byte="$(od -An -tu1 -j"$offset" -N1 "$1" | tr -d ' ')"
    printf "\\x$(printf '%02x' $(( byte ^ 255 )))" | dd of="$1" bs=1 seek="$offset" conv=notrunc status=none
}

# corrupted_nested.gz.zip: overwrite 64 KiB, 64 KiB after the start of the ZIP archive.
cat "$CLOUDS" "$CLOUDS" "$CLOUDS" | gzip -n -1 > "$WORK/nested.gz"
make_zip "$HERE/corrupted_nested.gz.zip" nested.gz 0
head -c 65536 /dev/zero | tr '\0' '\377' |
    dd of="$HERE/corrupted_nested.gz.zip" bs=65536 seek=1 conv=notrunc status=none

cp "$CLOUDS" "$WORK/clouds.jpg"
make_tar "$WORK/nested.tar" clouds.jpg
tar_size="$(stat -c %s "$WORK/nested.tar")"

make_zip "$HERE/corrupted_nested.tar.zip" nested.tar 0
corrupt_byte "$HERE/corrupted_nested.tar.zip" $(( tar_size / 2 ))

make_zip "$HERE/corrupted_nested_end.tar.zip" nested.tar 0
corrupt_byte "$HERE/corrupted_nested_end.tar.zip" $(( tar_size - 256 ))

cp "$SWF" "$WORK/valid.swf"
make_zip "$HERE/corrupted_nested.swf.zip" valid.swf 0
corrupt_byte "$HERE/corrupted_nested.swf.zip" $(( $(stat -c %s "$SWF") / 2 ))
