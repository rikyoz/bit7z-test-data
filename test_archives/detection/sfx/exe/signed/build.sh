#!/bin/bash
#
# Builds the test fixtures for signed installers (*_signed*.exe), in the parent folder.
#
# In a signed installer, the payload is between the PE executable and its certificate. The certificate is a part
# of the PE file: thus, the file has no data after its end, and 7-Zip gives the payload as the main subfile
# of the executable.
#
# Fixtures:
#   sfx.xz_signed.exe                  the payload is an XZ archive (valid.xz, which contains clouds.jpg).
#   encrypted_sfx.7z_signed_large.exe  the payload is a 7z archive with encrypted headers (password: "password"),
#                                      which contains clouds.jpg. The last section of the executable has 8 MiB of
#                                      filler data: a reader that searches for an archive only in the first 8 MiB
#                                      of the file does not find the payload.
#   sfx.elf_signed.exe                 the payload is an ELF executable (valid.elf).
#   sfx.data_signed.exe                the payload is not an archive (clouds.jpg).
#   sfx.msi_signed.exe                 the payload is an MSI package (product.msi) after 512 bytes of filler data:
#                                      a reader must search for the package in the main subfile.
#   sfx.msi_split_signed.exe           as sfx.msi_signed.exe, with the package product_split.msi.
#   sfx.nsis_signed.exe                sfx.nsis.exe with a signature.
#
# build_msi.ps1 builds the MSI packages, and ../nsis/sfx.nsis.nsi builds the NSIS installer.
#
# The script signs the files with a new self-signed certificate, and deletes the private key at the end.
# Thus, each run gives different signatures, and Windows does not trust them. The other data does not change,
# except the checksum of the executable.
#
# Requirements (Linux): openssl and osslsigncode.
#
# Usage: ./build.sh
#
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUTPUT="$HERE/.."
VALID="$HERE/../../../valid"
ENCRYPTED_SFX="$OUTPUT/encrypted_sfx.7z.exe"
NSIS_INSTALLER="$OUTPUT/sfx.nsis.exe"
IMAGE="$HERE/../../../../../test_filesystem/folder/clouds.jpg"

fail() {
    echo "build.sh: $*" >&2
    exit 1
}

# ---------- Prerequisites ----------
missing=()
for tool in openssl osslsigncode; do
    command -v "$tool" > /dev/null 2>&1 || missing+=( "$tool" )
done
(( ${#missing[@]} == 0 )) || fail "missing required tools: ${missing[*]}"
for file in "$VALID/valid.exe" "$VALID/valid.xz" "$VALID/valid.elf" "$ENCRYPTED_SFX" "$IMAGE" "$NSIS_INSTALLER" \
    "$HERE/product.msi" "$HERE/product_split.msi"; do
    [[ -f "$file" ]] || fail "file not found: $file"
done

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# ---------- PE files ----------
read_uint() {  # file, offset, size in bytes
    od -An -v --endian=little -t "u$3" -j "$2" -N "$3" "$1" | tr -d ' '
}

write_uint32() {  # file, offset, value
    local bytes
    printf -v bytes '\\x%02x\\x%02x\\x%02x\\x%02x' \
        $(( $3 & 0xFF )) $(( ($3 >> 8) & 0xFF )) $(( ($3 >> 16) & 0xFF )) $(( ($3 >> 24) & 0xFF ))
    printf '%b' "$bytes" | dd of="$1" bs=1 seek="$2" conv=notrunc status=none
}

# The certificate table is the data directory with the index 4, and each directory has 8 bytes.
# The data directories start at byte 96 of the optional header in a PE32 file, and at byte 112 in a PE32+ file.
certificate_entry() {  # file
    local pe directories
    pe=$(read_uint "$1" 0x3C 4)
    case $(read_uint "$1" $(( pe + 24 )) 2) in
        $(( 0x10B ))) directories=96 ;;
        $(( 0x20B ))) directories=112 ;;
        *) fail "not a PE file: $1" ;;
    esac
    echo $(( pe + 24 + directories + 4 * 8 ))
}

# Adds filler data to the last section, which must also be the last data of the file.
grow_last_section() {  # file, size
    local pe sections optional_header_size section raw_size raw_offset
    pe=$(read_uint "$1" 0x3C 4)
    sections=$(read_uint "$1" $(( pe + 6 )) 2)
    optional_header_size=$(read_uint "$1" $(( pe + 20 )) 2)
    section=$(( pe + 24 + optional_header_size + 40 * (sections - 1) ))
    raw_size=$(read_uint "$1" $(( section + 16 )) 4)
    raw_offset=$(read_uint "$1" $(( section + 20 )) 4)
    (( raw_offset + raw_size == $(stat -c %s "$1") )) || fail "the last section is not at the end of the file: $1"

    write_uint32 "$1" $(( section + 16 )) $(( raw_size + $2 ))
    head -c "$2" /dev/zero | tr '\0' 'X' >> "$1"
}

# ---------- Executables and payloads ----------
EXECUTABLE="$VALID/valid.exe"
for file in "$EXECUTABLE" "$NSIS_INSTALLER"; do
    entry=$(certificate_entry "$file")
    (( $(read_uint "$file" "$entry" 4) == 0 )) || fail "already signed: $file"
done

LARGE_EXECUTABLE="$WORK/large_executable"
cp "$EXECUTABLE" "$LARGE_EXECUTABLE"
grow_last_section "$LARGE_EXECUTABLE" $(( 8 * 1024 * 1024 ))

archive_offset=$(LC_ALL=C grep -obUaP -m 1 '7z\xBC\xAF\x27\x1C' "$ENCRYPTED_SFX" | cut -d : -f 1)
[[ "$archive_offset" =~ ^[0-9]+$ ]] || fail "expected one 7z archive in $ENCRYPTED_SFX"
tail -c +$(( archive_offset + 1 )) "$ENCRYPTED_SFX" > "$WORK/encrypted.7z"

for name in product product_split; do
    { head -c 512 /dev/zero | tr '\0' '\245'; cat "$HERE/$name.msi"; } > "$WORK/$name"
done

# ---------- Signature ----------
openssl req -x509 -newkey rsa:2048 -sha256 -nodes -days 3650 -subj "/CN=bit7z test fixtures" \
    -addext "keyUsage=critical,digitalSignature" -addext "extendedKeyUsage=codeSigning" \
    -keyout "$WORK/key.pem" -out "$WORK/certificate.pem" > "$WORK/openssl.log" 2>&1 \
    || { cat "$WORK/openssl.log" >&2; exit 1; }

build_signed() {  # name, executable, payload (/dev/null if the executable already contains it)
    local unsigned="$WORK/unsigned.exe" signed="$WORK/$1"
    cat "$2" "$3" > "$unsigned"
    osslsigncode sign -h sha256 -certs "$WORK/certificate.pem" -key "$WORK/key.pem" \
        -in "$unsigned" -out "$signed" > "$WORK/sign.log" 2>&1 || { cat "$WORK/sign.log" >&2; exit 1; }

    # The payload must be immediately before the certificate, with not more than 7 bytes of padding.
    local payload_offset payload_size entry offset size padding
    payload_offset=$(stat -c %s "$2")
    payload_size=$(stat -c %s "$3")
    entry=$(certificate_entry "$signed")
    offset=$(read_uint "$signed" "$entry" 4)
    size=$(read_uint "$signed" $(( entry + 4 )) 4)
    padding=$(( offset - payload_offset - payload_size ))
    cmp -n "$payload_size" -i "$payload_offset:0" "$signed" "$3" || fail "$1: the payload is not after the executable"
    (( padding >= 0 && padding < 8 )) || fail "$1: the certificate is not after the payload"
    (( size > 0 && offset + size == $(stat -c %s "$signed") )) || fail "$1: the certificate is not at the end"

    cp "$signed" "$OUTPUT/$1"
    stat -c '%s %n' "$signed" | sed "s|$WORK/||"
}
build_signed sfx.xz_signed.exe "$EXECUTABLE" "$VALID/valid.xz"
build_signed encrypted_sfx.7z_signed_large.exe "$LARGE_EXECUTABLE" "$WORK/encrypted.7z"
build_signed sfx.elf_signed.exe "$EXECUTABLE" "$VALID/valid.elf"
build_signed sfx.data_signed.exe "$EXECUTABLE" "$IMAGE"
build_signed sfx.msi_signed.exe "$EXECUTABLE" "$WORK/product"
build_signed sfx.msi_split_signed.exe "$EXECUTABLE" "$WORK/product_split"
build_signed sfx.nsis_signed.exe "$NSIS_INSTALLER" /dev/null
