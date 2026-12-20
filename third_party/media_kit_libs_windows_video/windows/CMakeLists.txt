# This file is a part of media_kit (https://github.com/media-kit/media-kit).
#
# Copyright © 2021 & onwards, Hitesh Kumar Saini <saini123hitesh@gmail.com>.
# All rights reserved.
# Use of this source code is governed by MIT license that can be found in the LICENSE file.

cmake_minimum_required(VERSION 3.14)

# This option is read by the other packages which are part of package:media_kit.
option(MEDIA_KIT_LIBS_AVAILABLE "package:media_kit libraries are available." ON)

set(PROJECT_NAME "media_kit_libs_windows_video")
project(${PROJECT_NAME} LANGUAGES CXX)

# Deal with MSVC incompatiblity
add_compile_definitions(_DISABLE_CONSTEXPR_MUTEX_CONSTRUCTOR)

# ------------------------------------------------------------------------------
function(download_and_verify url md5 locationForArchive)
  # Check if the archive exists.
  if(EXISTS "${locationForArchive}")
    file(MD5 "${locationForArchive}" ARCHIVE_MD5)

    # If MD5 doesn't match, delete the archive to download again.
    if(NOT md5 STREQUAL ARCHIVE_MD5)
      file(REMOVE "${locationForArchive}")
      message(STATUS "MD5 mismatch. File deleted.")
    endif()
  endif()

  # Download the archive if it doesn't exist.
  if(NOT EXISTS "${locationForArchive}")
    message(STATUS "Downloading archive from ${url}...")
    file(DOWNLOAD "${url}" "${locationForArchive}")
    message(STATUS "Downloaded archive to ${locationForArchive}.")

    # Verify MD5 of the newly downloaded file.
    file(MD5 "${locationForArchive}" ARCHIVE_MD5)

    if(md5 STREQUAL ARCHIVE_MD5)
      message(STATUS "${locationForArchive} Verification successful.")
    else()
      message(FATAL_ERROR "${locationForArchive} Integrity check failed, please try to re-build project again.")
    endif()
  endif()
endfunction()

function(check_directory_exists_and_not_empty dir result_var)
  # Check if the directory exists
  if(EXISTS "${dir}")
    # Check if the directory is not empty
    file(GLOB dir_contents "${dir}/*")

    if(dir_contents)
      set(${result_var} TRUE PARENT_SCOPE)
    else()
      set(${result_var} FALSE PARENT_SCOPE)
      message(STATUS "Directory ${dir} exists but is empty!")
    endif()
  else()
    set(${result_var} FALSE PARENT_SCOPE)
    message(STATUS "Directory ${dir} does not exist!")
  endif()
endfunction()

# libmpv archive containing the pre-built shared libraries & headers.
# Vendored override of media_kit_libs_windows_video 1.0.11: the upstream pub
# release only bundles x64 binaries. Select the matching archive for the
# target architecture (passed by `flutter build windows` via
# FLUTTER_TARGET_PLATFORM) so windows-arm64 builds link and ship ARM64
# libmpv/ANGLE instead of x64 ones.
if(FLUTTER_TARGET_PLATFORM STREQUAL "windows-x64")
  # x64: unchanged from upstream 1.0.11.
  set(LIBMPV "mpv-dev-x86_64-20230924-git-652a1dd.7z")
  set(LIBMPV_URL "https://github.com/media-kit/libmpv-win32-video-build/releases/download/2023-09-24/${LIBMPV}")
  set(LIBMPV_MD5 "a832ef24b3a6ff97cd2560b5b9d04cd8")
elseif(FLUTTER_TARGET_PLATFORM STREQUAL "windows-arm64")
  # ARM64: official media-kit aarch64 libmpv build.
  set(LIBMPV "mpv-dev-aarch64-20241021-git-0f78584.7z")
  set(LIBMPV_URL "https://github.com/media-kit/libmpv-win32-video-cmake/releases/download/20241021/${LIBMPV}")
  set(LIBMPV_MD5 "5b507a35db13eee6cb7eb21e8be7c83d")
else()
  message(FATAL_ERROR "media_kit_libs_windows_video: unsupported FLUTTER_TARGET_PLATFORM '${FLUTTER_TARGET_PLATFORM}'")
endif()

# Download location of the libmpv archive.
set(LIBMPV_ARCHIVE "${CMAKE_BINARY_DIR}/${LIBMPV}")
set(LIBMPV_SRC "${CMAKE_BINARY_DIR}/libmpv")

download_and_verify(
  ${LIBMPV_URL}
  ${LIBMPV_MD5}
  ${LIBMPV_ARCHIVE}
)

check_directory_exists_and_not_empty(${LIBMPV_SRC} LIBMPV_SRC_VALID)

# Extract the libmpv archive at configure time.
# CMake's libarchive-backed `tar` cannot decode every .7z stream (newer LZMA2
# archives fail with "Lzma library error: Invalid options"), so use real 7-Zip
# when available (GitHub Windows runners ship it) and fall back to `cmake -E
# tar` otherwise.
find_program(SEVENZ_EXECUTABLE
  NAMES 7z 7za
  PATHS "C:/Program Files/7-Zip" "C:/Program Files (x86)/7-Zip"
)

if(NOT LIBMPV_SRC_VALID)
  message(STATUS "Extracting ${LIBMPV}...")
  make_directory("${LIBMPV_SRC}")
  if(SEVENZ_EXECUTABLE)
    execute_process(
      COMMAND "${SEVENZ_EXECUTABLE}" x -y "-o${LIBMPV_SRC}" "${LIBMPV_ARCHIVE}"
      RESULT_VARIABLE LIBMPV_EXTRACT_RESULT
      OUTPUT_QUIET
    )
    if(NOT LIBMPV_EXTRACT_RESULT EQUAL 0)
      message(FATAL_ERROR "Failed to extract ${LIBMPV}: ${LIBMPV_EXTRACT_RESULT}")
    endif()
    # The archive stores headers under include/mpv/ but media_kit_video
    # includes <client.h> etc. directly; flatten like upstream's xcopy dance.
    if(EXISTS "${LIBMPV_SRC}/include/mpv")
      file(RENAME "${LIBMPV_SRC}/include/mpv" "${LIBMPV_SRC}/mpv_include")
      file(REMOVE_RECURSE "${LIBMPV_SRC}/include")
      file(RENAME "${LIBMPV_SRC}/mpv_include" "${LIBMPV_SRC}/include")
    endif()
    if(NOT EXISTS "${LIBMPV_SRC}/include/client.h")
      message(FATAL_ERROR "libmpv headers missing after extraction: ${LIBMPV_SRC}/include/client.h")
    endif()
  else()
    add_custom_target("${PROJECT_NAME}_LIBMPV_EXTRACT" ALL)
    add_custom_command(
      TARGET "${PROJECT_NAME}_LIBMPV_EXTRACT"
      COMMAND "${CMAKE_COMMAND}" -E tar xzf "\"${LIBMPV_ARCHIVE}\""
      COMMAND xcopy "\"${LIBMPV_SRC}/include/mpv\"" "\"${LIBMPV_SRC}/mpv\"" /E /H /C /I
      COMMAND rmdir "\"${LIBMPV_SRC}/include\"" /S /Q
      COMMAND ren "\"${LIBMPV_SRC}/mpv\"" "\"include\""
      WORKING_DIRECTORY "${LIBMPV_SRC}"
    )
  endif()
endif()

# ------------------------------------------------------------------------------

# ANGLE archive containing the pre-built shared libraries & headers.
if(FLUTTER_TARGET_PLATFORM STREQUAL "windows-arm64")
  # ARM64 ANGLE build (same layout as upstream ANGLE.7z). The upstream
  # alexmercerind release only contains x64 binaries.
  set(ANGLE "ANGLE_WINARM64.7z")
  set(ANGLE_URL "https://github.com/talynone/flutter-windows-ANGLE-OpenGL-ES/releases/download/v1.0.1/${ANGLE}")
  set(ANGLE_MD5 "b56aaae894ccf6c8ee90b59ee642a787")
else()
  set(ANGLE "ANGLE.7z")
  set(ANGLE_URL "https://github.com/alexmercerind/flutter-windows-ANGLE-OpenGL-ES/releases/download/v1.0.1/${ANGLE}")
  set(ANGLE_MD5 "e866f13e8d552348058afaafe869b1ed")
endif()
# Download URL & MD5 hash of the ANGLE archive.

# Download location of the ANGLE archive.
set(ANGLE_ARCHIVE "${CMAKE_BINARY_DIR}/${ANGLE}")
set(ANGLE_SRC "${CMAKE_BINARY_DIR}/ANGLE")

download_and_verify(
  ${ANGLE_URL}
  ${ANGLE_MD5}
  ${ANGLE_ARCHIVE}
)

check_directory_exists_and_not_empty(${ANGLE_SRC} ANGLE_SRC_VALID)

# Extract the ANGLE archive at configure time (see libmpv note above).
if(NOT ANGLE_SRC_VALID)
  message(STATUS "Extracting ${ANGLE}...")
  make_directory("${ANGLE_SRC}")
  if(SEVENZ_EXECUTABLE)
    execute_process(
      COMMAND "${SEVENZ_EXECUTABLE}" x -y "-o${ANGLE_SRC}" "${ANGLE_ARCHIVE}"
      RESULT_VARIABLE ANGLE_EXTRACT_RESULT
      OUTPUT_QUIET
    )
    if(NOT ANGLE_EXTRACT_RESULT EQUAL 0)
      message(FATAL_ERROR "Failed to extract ${ANGLE}: ${ANGLE_EXTRACT_RESULT}")
    endif()
    if(NOT EXISTS "${ANGLE_SRC}/include/EGL/egl.h")
      message(FATAL_ERROR "ANGLE headers missing after extraction: ${ANGLE_SRC}/include/EGL/egl.h")
    endif()
  else()
    add_custom_target("${PROJECT_NAME}_ANGLE_EXTRACT" ALL)
    add_custom_command(
      TARGET "${PROJECT_NAME}_ANGLE_EXTRACT"
      COMMAND "${CMAKE_COMMAND}" -E tar xzf "\"${ANGLE_ARCHIVE}\""
      WORKING_DIRECTORY "${ANGLE_SRC}"
    )
  endif()
endif()

# ------------------------------------------------------------------------------
set(PLUGIN_NAME "media_kit_libs_windows_video_plugin")

add_library(
  ${PLUGIN_NAME} SHARED
  "include/media_kit_libs_windows_video/media_kit_libs_windows_video_plugin_c_api.h"
  "media_kit_libs_windows_video_plugin_c_api.cpp"
)

apply_standard_settings(${PLUGIN_NAME})

set_target_properties(
  ${PLUGIN_NAME}
  PROPERTIES
  CXX_VISIBILITY_PRESET
  hidden
)
target_compile_definitions(
  ${PLUGIN_NAME}
  PRIVATE
  FLUTTER_PLUGIN_IMPL
)

target_include_directories(
  ${PLUGIN_NAME} INTERFACE
  "${CMAKE_CURRENT_SOURCE_DIR}/include"
)
target_link_libraries(
  ${PLUGIN_NAME}
  PRIVATE
  flutter
  flutter_wrapper_plugin
)

set(
  media_kit_libs_windows_video_bundled_libraries
  "${LIBMPV_SRC}/libmpv-2.dll"
  "${ANGLE_SRC}/d3dcompiler_47.dll"
  "${ANGLE_SRC}/libEGL.dll"
  "${ANGLE_SRC}/libGLESv2.dll"
  "${ANGLE_SRC}/vk_swiftshader.dll"
  "${ANGLE_SRC}/vulkan-1.dll"
  "${ANGLE_SRC}/zlib.dll"
  PARENT_SCOPE
)
