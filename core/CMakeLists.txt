cmake_minimum_required(VERSION 3.18)
project(sp_core VERSION 0.1.0 LANGUAGES C)

# sp_core: shared library (softphone_core.{so,dylib,dll} / static .a on iOS)
# wrapping baresip + libre. Build libre and baresip first with
# scripts/build_deps.sh, then point CMAKE_PREFIX_PATH at their prefix.

option(SP_SHARED "Build sp_core as a shared library" ON)
option(SP_BUILD_TESTS "Build the loopback test" ON)

set(CMAKE_C_STANDARD 11)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(CMAKE_C_VISIBILITY_PRESET hidden)

find_package(libre CONFIG REQUIRED)    # libre installs a CMake package config
find_package(OpenSSL REQUIRED)

# baresip has no CMake package config: point at its build + source dirs.
set(BARESIP_BUILD_DIR "" CACHE PATH "baresip build dir (has libbaresip.a)")
set(BARESIP_SOURCE_DIR "" CACHE PATH "baresip source dir")
if(MSVC)
  set(BARESIP_LIB "${BARESIP_BUILD_DIR}/libbaresip.lib")  # OUTPUT_NAME libbaresip
else()
  set(BARESIP_LIB "${BARESIP_BUILD_DIR}/libbaresip.a")
endif()
set(BARESIP_INCLUDE "${BARESIP_SOURCE_DIR}/include")
if(NOT EXISTS "${BARESIP_LIB}" OR NOT EXISTS "${BARESIP_INCLUDE}/baresip.h")
  message(FATAL_ERROR "Set BARESIP_BUILD_DIR and BARESIP_SOURCE_DIR "
                      "(see scripts/build_core.sh)")
endif()

# Codec / platform libraries required by the selected baresip modules
find_library(OPUS_LIB NAMES opus REQUIRED)

if(SP_SHARED)
  add_library(sp_core SHARED src/sp_core.c src/sp_trust.c)
else()
  add_library(sp_core STATIC src/sp_core.c src/sp_trust.c)
endif()

set_target_properties(sp_core PROPERTIES OUTPUT_NAME softphone_core)
target_include_directories(sp_core PUBLIC include PRIVATE ${BARESIP_INCLUDE})
target_compile_definitions(sp_core PRIVATE STATIC)

set(SP_LINK ${BARESIP_LIB} libre::re ${OPUS_LIB} OpenSSL::SSL OpenSSL::Crypto)

if(ANDROID)
  list(APPEND SP_LINK aaudio log m)
elseif(APPLE)
  list(APPEND SP_LINK "-framework AudioToolbox" "-framework CoreAudio"
                      "-framework AVFoundation" "-framework SystemConfiguration"
                      "-framework CoreFoundation" "-framework Security")
elseif(WIN32)
  list(APPEND SP_LINK ole32 ksuser winmm ws2_32 iphlpapi dnsapi crypt32)
else()
  find_library(PULSE_LIB pulse)          # only needed by the pulse module
  if(PULSE_LIB)
    list(APPEND SP_LINK ${PULSE_LIB})
  endif()
  list(APPEND SP_LINK m pthread dl resolv)
endif()

target_link_libraries(sp_core PRIVATE ${SP_LINK})

# Export ONLY the sp_* API. Without this the shared library would re-export
# every libre/baresip/opus/OpenSSL symbol and could clash with other native
# code in the app (e.g. a plugin that bundles its own OpenSSL).
if(SP_SHARED)
  if(APPLE)
    target_link_options(sp_core PRIVATE
      "-Wl,-exported_symbols_list,${CMAKE_CURRENT_SOURCE_DIR}/exports_apple.txt")
  elseif(NOT WIN32)   # Linux / Android (Windows exports only SP_API anyway)
    target_link_options(sp_core PRIVATE
      "-Wl,--version-script=${CMAKE_CURRENT_SOURCE_DIR}/exports.map"
      "-Wl,--exclude-libs,ALL")
  endif()
endif()

if(SP_BUILD_TESTS AND NOT ANDROID AND NOT IOS)
  add_executable(sp_core_test test/sp_core_test.c)
  target_link_libraries(sp_core_test PRIVATE sp_core pthread)
endif()

install(TARGETS sp_core LIBRARY DESTINATION lib ARCHIVE DESTINATION lib
        RUNTIME DESTINATION bin)
install(FILES include/sp_core.h DESTINATION include)
