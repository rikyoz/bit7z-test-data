#!/bin/bash
#
# Builds the ISO+UDF bridge test fixture in this folder.
#
# A bridge image has the volume descriptors and the directory trees of both ISO 9660 and UDF. The two trees point
# to the same file data. Many DVDs use this layout. The image has the ISO signature (CD001) at 0x8001 and a UDF
# signature (NSR0x) in one of the subsequent descriptors. The pure UDF images (e.g., valid/valid.udf) have BEA01
# at 0x8001 instead.
#
# Fixture:
#   iso_udf.iso  ISO 9660 (with Joliet and Rock Ridge) + UDF 1.02; it contains clouds.jpg, like valid/valid.iso.
#                7-Zip opens it as Udf because of its extension. The Iso handler of 7-Zip can also open it.
#
# Requirements (Linux): genisoimage (xorriso cannot write UDF).
#
# Usage: ./build.sh
#
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PAYLOAD="$HERE/../../../test_filesystem/folder/clouds.jpg"

if ! command -v genisoimage > /dev/null 2>&1; then
    echo "build.sh: missing required tool: genisoimage" >&2
    exit 1
fi
if [[ ! -f "$PAYLOAD" ]]; then
    echo "build.sh: payload not found: $PAYLOAD" >&2
    exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/src"
cp "$PAYLOAD" "$WORK/src/clouds.jpg"

rm -f "$HERE/iso_udf.iso"
genisoimage -quiet -no-pad -J -R -udf -V ISO_UDF -o "$HERE/iso_udf.iso" "$WORK/src"
