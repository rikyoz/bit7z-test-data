/*
 * Minimal AppImage runtime stub for the bit7z test fixtures.
 *
 * A real AppImage runtime mounts the payload and runs AppRun.
 * This stub only exits: the fixtures test archive format detection, not execution.
 * It has the ELF sections of the real type 2 runtime, because appimagetool writes into them.
 *
 * Build (x86_64 Linux):
 *   g++ -std=c++17 -Os -Wall -Wextra -Werror -nostdlib -static -no-pie -fno-exceptions -fno-rtti \
 *       -fno-asynchronous-unwind-tables -Wl,--build-id=none -Wl,-z,noseparate-code \
 *       -o runtime_stub runtime_stub.cpp
 *   strip -s runtime_stub
 *   printf 'AI\002' | dd of=runtime_stub bs=1 seek=8 conv=notrunc   # 'AI\001' for type 1
 *
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

namespace {
// The sections are empty (all zeros), like in a real runtime before appimagetool writes into them.
// The "used" attribute keeps them in the executable, because no code refers to them.
[[gnu::section( ".digest_md5" ), gnu::used]] const unsigned char kDigestMd5[ 16 ]{};
[[gnu::section( ".upd_info" ), gnu::used]] const unsigned char kUpdateInfo[ 1024 ]{};
[[gnu::section( ".sha256_sig" ), gnu::used]] const unsigned char kSignature[ 1024 ]{};
[[gnu::section( ".sig_key" ), gnu::used]] const unsigned char kSignatureKey[ 8192 ]{};
} // namespace

// The linker uses _start as the entry point, so it must not have a C++ mangled name.
extern "C" [[noreturn]] void _start() {
    // exit( 0 ) with a direct system call, because the stub does not link a C library.
    asm volatile( "mov $60, %eax\n\txor %edi, %edi\n\tsyscall" );
    __builtin_unreachable();
}
