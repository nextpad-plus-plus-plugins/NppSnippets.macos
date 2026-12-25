cmake_minimum_required(VERSION 3.20)
set(CMAKE_OSX_DEPLOYMENT_TARGET "11.0" CACHE STRING "Minimum macOS version")
set(CMAKE_OSX_ARCHITECTURES "arm64;x86_64" CACHE STRING "Universal binary")

project(NppSnippets VERSION 1.0.0 LANGUAGES C CXX OBJCXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_OBJCXX_STANDARD 17)

set(NPP_MACOS_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../../notepad-plus-plus-macos"
    CACHE PATH "Path to the notepad-plus-plus-macos checkout")

add_library(NppSnippets SHARED
    src/NppSnippetsPlugin.mm
    src/DlgConsole.mm
    src/SnippetsDialogs.mm
    src/Snippets.cpp
    src/Library.cpp
    src/SnippetsDB.cpp
    src/SqliteDB.cpp
    src/Options.cpp
    src/NppOptions.cpp
    src/Language.cpp
    src/compat/WinShim.cpp
    src/sqlite3.c
)
set_target_properties(NppSnippets PROPERTIES
    PREFIX ""
    SUFFIX ".dylib"
)

target_compile_options(NppSnippets PRIVATE
    $<$<COMPILE_LANGUAGE:OBJCXX>:-fobjc-arc>
)

target_include_directories(NppSnippets PRIVATE
    src
    src/compat
    "${NPP_MACOS_ROOT}/src"
    "${NPP_MACOS_ROOT}/scintilla/include"
)

find_library(COCOA_FRAMEWORK Cocoa REQUIRED)
target_link_libraries(NppSnippets PRIVATE ${COCOA_FRAMEWORK})
target_link_options(NppSnippets PRIVATE "-Wl,-current_version,${PROJECT_VERSION}")

if(NOT DEFINED NPP_PLUGIN_INSTALL_DIR)
    set(NPP_PLUGIN_INSTALL_DIR
        "$ENV{HOME}/Library/Application Support/Nextpad++/plugins/NppSnippets")
endif()
install(TARGETS NppSnippets DESTINATION "${NPP_PLUGIN_INSTALL_DIR}")
install(FILES resources/Template.sqlite
        DESTINATION "${NPP_PLUGIN_INSTALL_DIR}/resources")
install(FILES resources/snippets.png resources/snippets_dark.png
        DESTINATION "${NPP_PLUGIN_INSTALL_DIR}")
