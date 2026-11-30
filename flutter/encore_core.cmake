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

# Windows: the Visual C++ runtime beside the app, so it starts on a computer without it.
if(WIN32)
  set(CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS_SKIP TRUE)
  include(InstallRequiredSystemLibraries)
  install(FILES ${CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS}
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()
