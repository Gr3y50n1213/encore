# Builds the Rust core for Dart (core/encore-dart, which holds the audio engine too) and
# puts the library into the app's bundle, so `flutter run` and `flutter build` need nothing
# else. Needs cargo on PATH. Included by windows/ and linux/CMakeLists.txt.
#
# Always Cargo's release build: a debug build decodes audio far too slowly.

set(ENCORE_CORE_DIR "${CMAKE_CURRENT_LIST_DIR}/../core")
if(WIN32)
  set(ENCORE_DART_LIBRARY "${ENCORE_CORE_DIR}/target/release/encore_dart.dll")
else()
  set(ENCORE_DART_LIBRARY "${ENCORE_CORE_DIR}/target/release/libencore_dart.so")
endif()

find_program(ENCORE_CARGO cargo)
if(NOT ENCORE_CARGO)
  message(FATAL_ERROR "cargo was not found: install Rust to build the Encore core")
endif()

add_custom_target(encore_core ALL
  COMMAND "${ENCORE_CARGO}" build --locked --release -p encore-dart
  WORKING_DIRECTORY "${ENCORE_CORE_DIR}"
  BYPRODUCTS "${ENCORE_DART_LIBRARY}"
  COMMENT "Building the Encore core"
  VERBATIM)
add_dependencies(${BINARY_NAME} encore_core)

install(FILES "${ENCORE_DART_LIBRARY}"
  DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

# The licence texts of the crates in that library, for the app's licence page and the
# packages (tools/desktop/rust_licences.py).
# (FindPython3 passes over Windows' empty "python3" store alias.)
find_package(Python3 REQUIRED COMPONENTS Interpreter)
set(ENCORE_RUST_LICENSES "${CMAKE_BINARY_DIR}/RUST_LICENSES.txt")
add_custom_target(encore_licences ALL
  COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_LIST_DIR}/../tools/desktop/rust_licences.py"
    "${ENCORE_CORE_DIR}" encore-dart "${ENCORE_RUST_LICENSES}"
  BYPRODUCTS "${ENCORE_RUST_LICENSES}"
  COMMENT "Gathering the core's licence texts"
  VERBATIM)
add_dependencies(encore_licences encore_core)
add_dependencies(${BINARY_NAME} encore_licences)

install(FILES "${ENCORE_RUST_LICENSES}"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)

# The sound analysis's model and its notice (docs/adr/core-0019), beside the app's data.
install(FILES
    "${ENCORE_CORE_DIR}/encore-analysis/model/yamnet-v1.bin"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)
install(FILES "${ENCORE_CORE_DIR}/encore-analysis/model/NOTICE"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  RENAME "yamnet-v1.NOTICE.txt"
  COMPONENT Runtime)

# Windows: the Visual C++ runtime beside the app, so it starts on a computer without it.
if(WIN32)
  set(CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS_SKIP TRUE)
  include(InstallRequiredSystemLibraries)
  # On ARM, CMake also lists vcruntime140_1.dll, which only x64 programs use: the copy it
  # finds is x64, and packaging refuses a file for another processor.
  if(FLUTTER_TARGET_PLATFORM STREQUAL "windows-arm64" OR CMAKE_GENERATOR_PLATFORM STREQUAL "ARM64")
    list(FILTER CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS EXCLUDE REGEX "vcruntime140_1\\.dll$")
  endif()
  install(FILES ${CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS}
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()
