# SPDX-License-Identifier: GPL-3.0-or-later
cmake_minimum_required(VERSION 3.27)
project(mgem-terminal DESCRIPTION "A terminal for MGEM, a QML module on libghostty-vt" LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(CMAKE_CXX_VISIBILITY_PRESET hidden)
if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release)
endif()
add_compile_options(-Wall -Wextra)

# For a build of its own that only the tests use. With clang it also has the fuzzer, which needs libclang_rt.
option(CHECKED "Stop at faults with memory and numbers; needs libasan and libubsan, with clang compiler-rt" OFF)
if(CHECKED)
    add_compile_options(-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer -g)
    add_link_options(-fsanitize=address,undefined)
    if(CMAKE_CXX_COMPILER_ID STREQUAL "Clang")
        add_compile_options(-fsanitize=fuzzer-no-link)
    endif()
endif()

find_package(Qt6 6.8 REQUIRED COMPONENTS Quick Test Network)
find_package(PkgConfig REQUIRED)
pkg_check_modules(keyboard REQUIRED IMPORTED_TARGET wayland-client xkbcommon)
qt_standard_project_setup(REQUIRES 6.8)
# Built by library/build.sh, whose folder is given in CMAKE_PREFIX_PATH.
find_package(ghostty-vt REQUIRED CONFIG)

# What needs no window, for the plugin and the tests.
add_library(emulator STATIC src/Pty.cpp src/Emulator.cpp src/Keys.cpp src/Remote.cpp)
target_include_directories(emulator PUBLIC src)
target_link_libraries(emulator PUBLIC Qt6::Gui ghostty-vt::ghostty-vt-static)

find_program(QSB NAMES qsb qsb-qt6 HINTS ${QT6_INSTALL_PREFIX}/${QT6_INSTALL_BINS} REQUIRED)
set(SHADERS)
foreach(stage vert frag)
    set(made ${CMAKE_CURRENT_BINARY_DIR}/grid.${stage}.qsb)
    add_custom_command(OUTPUT ${made} DEPENDS src/grid.${stage}
        COMMAND ${QSB} $<$<STREQUAL:${stage},vert>:-b> --glsl "300 es,150" -o ${made}
            ${CMAKE_CURRENT_SOURCE_DIR}/src/grid.${stage}
        VERBATIM COMMAND_EXPAND_LISTS)
    list(APPEND SHADERS ${made})
endforeach()

set(MODULE_FOLDER ${CMAKE_CURRENT_BINARY_DIR}/qml/Mgem/Terminal)
qt_add_qml_module(mgem-terminal
    URI Mgem.Terminal
    VERSION 1.0
    PLUGIN_TARGET mgem-terminal
    OUTPUT_DIRECTORY ${MODULE_FOLDER}
    NO_CACHEGEN
    SOURCES src/Glyphs.cpp src/Grid.cpp src/Layout.cpp src/Signs.cpp src/TerminalItem.cpp src/TerminalItem.hpp
    QML_FILES qml/TerminalWindow.qml)
qt_add_resources(mgem-terminal shaders PREFIX /mgem/terminal BASE ${CMAKE_CURRENT_BINARY_DIR} FILES ${SHADERS})
target_link_libraries(mgem-terminal PRIVATE emulator Qt6::Quick PkgConfig::keyboard)
# The library is ours alone, also in a process that loads another copy.
target_link_options(mgem-terminal PRIVATE LINKER:--exclude-libs,ALL)

include(GNUInstallDirs)
install(TARGETS mgem-terminal LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR}/qt6/qml/Mgem/Terminal)
install(FILES ${MODULE_FOLDER}/qmldir ${MODULE_FOLDER}/mgem-terminal.qmltypes qml/TerminalWindow.qml
    DESTINATION ${CMAKE_INSTALL_LIBDIR}/qt6/qml/Mgem/Terminal)
install(PROGRAMS bin/mgem-terminal DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES app/terminal.qml DESTINATION ${CMAKE_INSTALL_DATADIR}/mgem-terminal)
install(FILES mgem-terminal.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)

enable_testing()
add_executable(emulator-test tests/emulator.cpp)
set_target_properties(emulator-test PROPERTIES AUTOMOC ON)
target_link_libraries(emulator-test PRIVATE emulator Qt6::Test)
add_test(NAME emulator COMMAND emulator-test)

# Feeds the terminal what no program would print. A short run here; "terminal/dev fuzz" runs it for long.
if(CHECKED AND CMAKE_CXX_COMPILER_ID STREQUAL "Clang")
    add_executable(fuzz tests/fuzz.cpp src/Glyphs.cpp src/Grid.cpp src/Signs.cpp)
    target_link_libraries(fuzz PRIVATE emulator Qt6::Quick)
    target_link_options(fuzz PRIVATE -fsanitize=fuzzer)
    # Long inputs from the start: one is a row of many steps, and the faults come after several.
    add_test(NAME fuzz COMMAND fuzz -max_total_time=20 -max_len=4096 -len_control=0 -timeout=30 -rss_limit_mb=4096
        -print_final_stats=1)
endif()

# Needs a window, so tests/session.sh runs it.
add_executable(item-test tests/item.cpp)
set_target_properties(item-test PROPERTIES AUTOMOC ON)
# The checks for faults make everything some times slower.
target_compile_definitions(item-test PRIVATE TERMINAL_IMPORT_PATH="${CMAKE_CURRENT_BINARY_DIR}/qml"
    LONGEST_WAIT=$<IF:$<BOOL:${CHECKED}>,600,150>)
target_link_libraries(item-test PRIVATE Qt6::Quick Qt6::Test Qt6::Network)
add_dependencies(item-test mgem-terminal)
