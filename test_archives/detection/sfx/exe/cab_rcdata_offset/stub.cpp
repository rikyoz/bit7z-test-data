/*
 * Minimal PE stub for the sfx.cab_rcdata_offset.exe test fixture.
 *
 * The stub only returns 0: the fixture tests archive format detection, not execution.
 * It does not link a C runtime, so the executable has only the sections that the fixture needs.
 *
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

// The linker uses start as the entry point (/ENTRY:start), so it must not have a C++ mangled name.
extern "C" auto __stdcall start() -> int {
    return 0;
}
