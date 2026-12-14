#!/bin/bash
#
# Builds the hybrid ISO test fixtures in this folder.
#
# A hybrid ISO is an ISO 9660 image with a partition table in its system area (the first 32 KiB, which ISO 9660
# does not use), so that the same file can boot from a USB drive. Most Linux live ISOs are hybrid. 7-Zip opens
# them as Iso, but their system area also contains the signatures of other formats:
# 0x55 0xAA at 0x1FE (MBR, and the FAT boot sector) and "EFI PART" at 0x200 (GPT).
#
# Both fixtures contain clouds.jpg, like valid/valid.iso, and a FAT EFI boot image (boot/efi.img) as their
# El Torito boot image. Like in the real ISOs, the partitions are inside the ISO image: 7-Zip opens the fixtures
# as Iso without "data after the end" warnings.
#
# Fixtures:
#   hybrid_gpt.iso  ISO + MBR + GPT; MBR and GPT have one partition, the EFI boot image (MBR type 0xEF).
#                   The MBR is like in Alpine 3.25 and Pop!_OS 24.04. The GPT of these ISOs also has a partition
#                   for the ISO image (it comes from the isohybrid MBR of syslinux, not used here).
#                   The GPT and MBR handlers of 7-Zip can also open it.
#   hybrid_mbr.iso  ISO + MBR only; one partition of type 0x96 from LBA 0 to the end, like in ReactOS 0.4.15.
#                   The partition starts at LBA 0, so the MBR handler of 7-Zip does not open it.
#
# Requirements (Linux): xorriso, mkfs.fat (dosfstools), mmd and mcopy (mtools).
#
# Usage: ./build.sh
#
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PAYLOAD="$HERE/../../../test_filesystem/folder/clouds.jpg"

missing=()
for tool in xorriso mkfs.fat mmd mcopy; do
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

mkdir -p "$WORK/src/boot"
cp "$PAYLOAD" "$WORK/src/clouds.jpg"

# EFI boot image: a small FAT image with one file.
mkfs.fat -C -n EFI "$WORK/src/boot/efi.img" 256 > /dev/null
printf 'bit7z test EFI partition\n' > "$WORK/readme.txt"
mmd -i "$WORK/src/boot/efi.img" ::/EFI ::/EFI/BOOT
mcopy -i "$WORK/src/boot/efi.img" "$WORK/readme.txt" ::/EFI/BOOT/readme.txt

rm -f "$HERE/hybrid_gpt.iso" "$HERE/hybrid_mbr.iso"
xorriso -as mkisofs -quiet -no-pad -J -R -V HYBRID_GPT \
    -e boot/efi.img -no-emul-boot -part_like_isohybrid -isohybrid-gpt-basdat \
    -o "$HERE/hybrid_gpt.iso" "$WORK/src"
xorriso -as mkisofs -quiet -no-pad -J -R -V HYBRID_MBR \
    -e boot/efi.img -no-emul-boot -part_like_isohybrid -iso_mbr_part_type 0x96 \
    -o "$HERE/hybrid_mbr.iso" "$WORK/src"
