; Builds the sfx.nsis_stored_zip.exe test fixture in the parent folder: an installer that contains a ZIP archive
; without compression. Thus, a search for signatures can find the ZIP archive in the installer:
; a reader must detect the NSIS installer, not the ZIP archive.
;
; Requirements: NSIS 3 (the fixture in this repository was built with NSIS 3.13).
;
; Usage: makensis sfx.nsis_stored_zip.nsi
;
; This Source Code Form is subject to the terms of the Mozilla Public
; License, v. 2.0. If a copy of the MPL was not distributed with this
; file, You can obtain one at https://mozilla.org/MPL/2.0/.

Unicode true
OutFile "..\sfx.nsis_stored_zip.exe"
SetCompress off
RequestExecutionLevel user
Section
  SetOutPath "$TEMP\bit7z"
  File "..\..\..\valid\valid.zip"
SectionEnd
