# Builds the sfx.cab_rcdata_offset.exe test fixture in the parent folder.
#
# The fixture is a PE executable with one RCDATA resource: 388 bytes of filler data, then a CAB archive
# (../../../valid/valid.cab). 7-Zip selects this resource as the main subfile of the executable.
# The CAB archive does not start at offset 0 of the resource: a reader must search for it in the main subfile
# (7-Zip shows "Offset = 388").
#
# Requirements: CMake 3.18 or newer, and MSVC or clang-cl (the stub uses MSVC linker options).
#
# Usage (from this folder; use a build folder outside the repository):
#   cmake -S . -B <build folder> -G "Visual Studio 17 2022" -A x64
#   cmake --build <build folder> --config Release
#
# /Brepro removes the time stamps, but the executable still records the version of the toolchain:
# another toolchain version can give a different file.
#
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

cmake_minimum_required( VERSION 3.18 )
project( bit7z_fixture_cab_rcdata_offset LANGUAGES CXX RC )

if( NOT MSVC )
    message( FATAL_ERROR "The stub needs MSVC or clang-cl." )
endif()

# The default flags of the configurations add debug information (with local paths) and runtime checks
# that need the C runtime. We remove them, and set the flags of the stub.
set( CMAKE_CXX_FLAGS "" )
foreach( config DEBUG RELEASE RELWITHDEBINFO MINSIZEREL )
    set( CMAKE_CXX_FLAGS_${config} "" )
    set( CMAKE_EXE_LINKER_FLAGS_${config} "" )
endforeach()

# The payload of the resource. CMake cannot write binary data with file(), but execute_process
# writes the output of "cmake -E cat" to the file without changes.
set( cab_archive "${CMAKE_CURRENT_SOURCE_DIR}/../../../valid/valid.cab" )
set( payload "${CMAKE_CURRENT_BINARY_DIR}/payload.bin" )
string( REPEAT "-" 388 filler )
file( WRITE "${CMAKE_CURRENT_BINARY_DIR}/filler.bin" "${filler}" )
execute_process(
    COMMAND "${CMAKE_COMMAND}" -E cat "${CMAKE_CURRENT_BINARY_DIR}/filler.bin" "${cab_archive}"
    OUTPUT_FILE "${payload}"
    COMMAND_ERROR_IS_FATAL ANY
)
# If the CAB archive changes, CMake configures the project again and makes a new payload.
set_property( DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${cab_archive}" )

add_executable( stub stub.cpp stub.rc )
set_source_files_properties( stub.rc PROPERTIES OBJECT_DEPENDS "${payload}" )
target_include_directories( stub PRIVATE "${CMAKE_CURRENT_BINARY_DIR}" )
target_compile_options( stub PRIVATE $<$<COMPILE_LANGUAGE:CXX>:/O1 /GS- /Brepro> )
target_link_options( stub PRIVATE
    /ENTRY:start /NODEFAULTLIB /SUBSYSTEM:CONSOLE /MANIFEST:NO /DEBUG:NONE /INCREMENTAL:NO /Brepro
)
add_custom_command( TARGET stub POST_BUILD
    COMMAND "${CMAKE_COMMAND}" -E copy "$<TARGET_FILE:stub>" "${CMAKE_CURRENT_SOURCE_DIR}/../sfx.cab_rcdata_offset.exe"
    VERBATIM
)
