cmake_minimum_required(VERSION 3.13)
project(runner LANGUAGES CXX)

set(BINARY_NAME "nai_launcher")
set(APPLICATION_ID "com.aaalice.nai_launcher")

cmake_policy(SET CMP0063 NEW)

set(CMAKE_INSTALL_RPATH "$ORIGIN/lib")

if(FLUTTER_TARGET_PLATFORM_SYSROOT)
  set(CMAKE_SYSROOT ${FLUTTER_TARGET_PLATFORM_SYSROOT})
  set(CMAKE_FIND_ROOT_PATH ${CMAKE_SYSROOT})
  set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
  set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
  set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
  set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
endif()

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE "Debug" CACHE
    STRING "Flutter build mode" FORCE)
  set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS
    "Debug" "Profile" "Release")
endif()

function(APPLY_STANDARD_SETTINGS TARGET)
  target_compile_features(${TARGET} PUBLIC cxx_std_14)
  target_compile_options(${TARGET} PRIVATE -Wall -Werror)
  target_compile_options(${TARGET} PRIVATE "$<$<NOT:$<CONFIG:Debug>>:-O3>")
  target_compile_definitions(${TARGET} PRIVATE "$<$<NOT:$<CONFIG:Debug>>:NDEBUG>")
endfunction()

set(FLUTTER_MANAGED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/flutter")
add_subdirectory(${FLUTTER_MANAGED_DIR})

find_package(PkgConfig REQUIRED)
pkg_check_modules(GTK REQUIRED IMPORTED_TARGET gtk+-3.0)

add_subdirectory("runner")

add_dependencies(${BINARY_NAME} flutter_assemble)

set_target_properties(${BINARY_NAME}
  PROPERTIES
  RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/intermediates_do_not_run"
)

include(flutter/generated_plugins.cmake)

# AppIndicator's pkg-config entry can include libraries the plugin never uses.
target_link_options(tray_manager_plugin PRIVATE "LINKER:--as-needed")

# Keep Flutter's native exit request connected without changing the Pub cache.
find_program(PATCH_EXECUTABLE patch REQUIRED)
get_target_property(WINDOW_MANAGER_DIR window_manager_plugin SOURCE_DIR)
set(WINDOW_MANAGER_SOURCE "${WINDOW_MANAGER_DIR}/window_manager_plugin.cc")
set(WINDOW_MANAGER_PATCH "${CMAKE_CURRENT_SOURCE_DIR}/window-manager-close.patch")
set(WINDOW_MANAGER_PATCHED "${CMAKE_CURRENT_BINARY_DIR}/window_manager_plugin.cc")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
  "${WINDOW_MANAGER_SOURCE}" "${WINDOW_MANAGER_PATCH}")
execute_process(
  COMMAND "${PATCH_EXECUTABLE}" --batch --forward --fuzz=0 --ignore-whitespace
    --output "${WINDOW_MANAGER_PATCHED}" "${WINDOW_MANAGER_SOURCE}"
    "${WINDOW_MANAGER_PATCH}"
  RESULT_VARIABLE WINDOW_MANAGER_PATCH_RESULT
  OUTPUT_VARIABLE WINDOW_MANAGER_PATCH_OUTPUT
  ERROR_VARIABLE WINDOW_MANAGER_PATCH_ERROR)
if(NOT WINDOW_MANAGER_PATCH_RESULT STREQUAL "0")
  message(FATAL_ERROR "Failed to patch window_manager: ${WINDOW_MANAGER_PATCH_OUTPUT}${WINDOW_MANAGER_PATCH_ERROR}")
endif()
set_property(TARGET window_manager_plugin PROPERTY SOURCES "${WINDOW_MANAGER_PATCHED}")
target_include_directories(window_manager_plugin PRIVATE "${WINDOW_MANAGER_DIR}")

if(CMAKE_CXX_COMPILER_ID MATCHES "Clang")
  target_compile_options(tray_manager_plugin PRIVATE
    -Wno-error=deprecated-declarations)
  target_compile_options(flutter_secure_storage_linux_plugin PRIVATE
    -Wno-error=deprecated-literal-operator)
endif()

set(BUILD_BUNDLE_DIR "${PROJECT_BINARY_DIR}/bundle")
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
  set(CMAKE_INSTALL_PREFIX "${BUILD_BUNDLE_DIR}" CACHE PATH "..." FORCE)
endif()

install(CODE "
  file(REMOVE_RECURSE \"${BUILD_BUNDLE_DIR}/\")
  " COMPONENT Runtime)

set(INSTALL_BUNDLE_DATA_DIR "${CMAKE_INSTALL_PREFIX}/data")
set(INSTALL_BUNDLE_LIB_DIR "${CMAKE_INSTALL_PREFIX}/lib")

install(TARGETS ${BINARY_NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_ICU_DATA_FILE}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

# The generated list copies plugin binaries verbatim. Install the CMake
# targets so the bundled copies find Flutter beside them instead.
foreach(plugin IN LISTS FLUTTER_PLUGIN_LIST)
  set_target_properties(${plugin}_plugin PROPERTIES INSTALL_RPATH "$ORIGIN")
  install(TARGETS ${plugin}_plugin LIBRARY DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
  list(REMOVE_ITEM PLUGIN_BUNDLED_LIBRARIES "$<TARGET_FILE:${plugin}_plugin>")
endforeach()

foreach(bundled_library ${PLUGIN_BUNDLED_LIBRARIES})
  install(FILES "${bundled_library}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endforeach(bundled_library)

set(NATIVE_ASSETS_DIR "${PROJECT_BUILD_DIR}native_assets/linux/")
install(DIRECTORY "${NATIVE_ASSETS_DIR}"
   DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
   COMPONENT Runtime)

set(FLUTTER_ASSET_DIR_NAME "flutter_assets")
install(CODE "
  file(REMOVE_RECURSE \"${INSTALL_BUNDLE_DATA_DIR}/${FLUTTER_ASSET_DIR_NAME}\")
  " COMPONENT Runtime)
install(DIRECTORY "${PROJECT_BUILD_DIR}/${FLUTTER_ASSET_DIR_NAME}"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)

if(NOT CMAKE_BUILD_TYPE MATCHES "Debug")
  install(FILES "${AOT_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()
