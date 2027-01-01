# SPDX-License-Identifier: GPL-3.0-or-later
cmake_minimum_required(VERSION 3.27)
project(mgem-frame DESCRIPTION "MGEM's window frame on other programs, a plugin for Hyprland" LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release)
endif()
add_compile_options(-Wall -Wextra -Wno-unused-parameter -Wno-missing-field-initializers)

# The headers of the Hyprland that MGEM runs, from the package mgem-hyprland-devel.
list(PREPEND CMAKE_PREFIX_PATH /usr/lib64/mgem/hyprland)
find_package(PkgConfig REQUIRED)
pkg_check_modules(HYPRLAND REQUIRED IMPORTED_TARGET hyprland libeis-1.0 pangocairo)

add_library(mgem-frame MODULE src/main.cpp src/Decorations.cpp src/Depth.cpp src/Drawing.cpp src/Frame.cpp src/Mouse.cpp
    src/Requests.cpp src/Stacks.cpp src/Strip.cpp)
# Its symbols are not hidden: the plugin shares Hyprland's global objects by them.
set_target_properties(mgem-frame PROPERTIES PREFIX "")
target_precompile_headers(mgem-frame PRIVATE src/Hyprland.hpp)
target_link_libraries(mgem-frame PRIVATE PkgConfig::HYPRLAND)
# Hyprland's headers name many libraries that the plugin calls nothing of.
target_link_options(mgem-frame PRIVATE LINKER:--as-needed)

include(GNUInstallDirs)
install(TARGETS mgem-frame LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR}/mgem)

enable_testing()
option(SANITIZE "Have the tests stop at faults with memory and numbers; needs libasan and libubsan" OFF)
foreach(name measures titles)
    add_executable(${name} tests/${name}.cpp)
    target_include_directories(${name} PRIVATE src)
    if(SANITIZE)
        target_compile_options(${name} PRIVATE -fsanitize=address,undefined -fno-sanitize-recover=all)
        target_link_options(${name} PRIVATE -fsanitize=address,undefined)
    endif()
endforeach()
add_test(NAME measures COMMAND measures)
add_test(NAME titles COMMAND titles ${CMAKE_CURRENT_SOURCE_DIR}/tests/patterns.js)
