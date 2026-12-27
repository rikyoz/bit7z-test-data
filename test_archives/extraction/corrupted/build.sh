#!/bin/bash
#
# Builds the corrupted_nested.gz.zip test fixture in this folder.
#
# The fixture is a ZIP archive that stores, uncompressed, a GZip archive (nested.gz). Some bytes near the start of the
# GZip data are overwritten, so both archives are corrupted, but they fail at different points:
#   - the GZip archive fails soon after the overwritten bytes, with a data error;
#   - the ZIP archive fails only at the end of its item, with a CRC error.
#
# A program that reads the GZip archive from the ZIP one, without extracting it first, finds the data error before
# the CRC error. For this, the GZip archive must be larger than the input buffer of 7-Zip's Deflate decoder (1 MiB).
# Its content is three copies of clouds.jpg, which Deflate cannot shrink much: JPEG data is already compressed, and
# the copies are farther apart than the Deflate window (32 KiB).
#
# Requirements: gzip, zip.
#
# Usage: ./build.sh
#
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PAYLOAD="$HERE/../../../test_filesystem/folder/clouds.jpg"
OUTPUT="$HERE/corrupted_nested.gz.zip"

missing=()
for tool in gzip zip; do
    command -v "$tool" > /dev/null 2>&1 || missing+=( "$tool" )
done
if (( ${#missing[@]} > 0 )); then
    echo "build.sh: missing required tools: ${missing[*]}" >&2
    exit 1
fi
if [[ ! -f "$PAYLOAD" ]]; then
    echo "build.sh: payload not found: $PAYLOAD" >&2
    exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Fixed timestamps, so that each build gives the same bytes.
cat "$PAYLOAD" "$PAYLOAD" "$PAYLOAD" | gzip -n -1 > "$WORK/nested.gz"
TZ=UTC touch -d '2026-01-01 00:00:00' "$WORK/nested.gz"
( cd "$WORK" && TZ=UTC zip -q -X -0 nested.gz.zip nested.gz )

# Overwrite 64 KiB of the GZip data, 64 KiB after the start of the ZIP archive.
head -c 65536 /dev/zero | tr '\0' '\377' |
    dd of="$WORK/nested.gz.zip" bs=65536 seek=1 conv=notrunc status=none

mv "$WORK/nested.gz.zip" "$OUTPUT"
