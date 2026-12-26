; Builds the sfx.nsis.exe test fixture in the parent folder: an installer with solid LZMA compression.
; For the signed version of the installer (sfx.nsis_signed.exe), see ../signed/build.sh.
;
; Requirements: NSIS 3 (the fixture in this repository was built with NSIS 3.13).
;
; Usage: makensis sfx.nsis.nsi
;
; This Source Code Form is subject to the terms of the Mozilla Public
; License, v. 2.0. If a copy of the MPL was not distributed with this
; file, You can obtain one at https://mozilla.org/MPL/2.0/.

Unicode true
OutFile "..\sfx.nsis.exe"
SetCompressor /SOLID lzma
RequestExecutionLevel user
Section
  SetOutPath "$TEMP\bit7z"
  File "..\..\..\..\..\test_filesystem\italy.svg"
SectionEnd
