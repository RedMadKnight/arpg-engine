# The engine's native module (GDExtension): reads the game's archives and formats directly.
#
#   cmake -S native -B native/build
#   cmake --build native/build --config Release
#
# The library goes to bin/, where d3native.gdextension looks for it.
cmake_minimum_required(VERSION 3.17)
project(d3native LANGUAGES CXX)

set(GODOTCPP_TARGET "template_release" CACHE STRING "")
# the readers report bad data with C++ exceptions; godot-cpp turns them off by default (-fno-exceptions)
set(GODOTCPP_DISABLE_EXCEPTIONS OFF CACHE BOOL "")
add_subdirectory(godot-cpp)

add_library(d3native SHARED
    src/register_types.cpp
    src/d3_game.cpp src/d3_game.h
    src/d3_cloth.cpp src/d3_cloth.h
    src/d3_particles.cpp src/d3_particles.h src/d3_ragdoll.cpp src/d3_ragdoll.h
    src/d3_walk_grid.cpp src/d3_walk_grid.h
    src/d3/inflate.cpp src/d3/inflate.h
    src/d3/cpk.cpp src/d3/cpk.h src/d3/archive.h
    src/d3/mpq.cpp src/d3/mpq.h src/d3/casc.cpp src/d3/casc.h src/d3/decompress.cpp src/d3/decompress.h
    src/d3/game_folder.cpp src/d3/game_folder.h
    src/d3/texture.cpp src/d3/texture.h
    src/d3/toc.cpp src/d3/toc.h
    src/d3/appearance.cpp src/d3/appearance.h
    src/d3/animation.cpp src/d3/animation.h src/d3/view.h src/d3/tags.h
    src/d3/world.cpp src/d3/world.h
    src/d3/balance.cpp src/d3/balance.h
    src/d3/sound.cpp src/d3/sound.h src/d3/vorbis_headers.h
    src/d3/conversation.cpp src/d3/conversation.h
    src/d3/light.cpp src/d3/light.h src/d3/journal.cpp src/d3/journal.h
    src/d3/surface.cpp src/d3/surface.h src/d3/ui.cpp src/d3/ui.h src/d3/explosion.cpp src/d3/explosion.h src/d3/cloth_trail.cpp src/d3/cloth_trail.h
    src/d3/text.cpp src/d3/text.h
    src/d3/particle.cpp src/d3/particle.h
    src/d3/power.cpp src/d3/power.h
    src/d3/navigation.cpp src/d3/navigation.h src/d3/collision.cpp src/d3/collision.h
    src/d3/gltf.cpp src/d3/gltf.h
    src/d3/save.cpp src/d3/save.h
    src/d3/ai.cpp src/d3/ai.h src/d3/quest.cpp src/d3/quest.h src/d3/script.cpp src/d3/script.h
)
target_include_directories(d3native PRIVATE src)
target_link_libraries(d3native PRIVATE godot-cpp)
if(MSVC)
    target_compile_options(d3native PRIVATE /utf-8)
    target_compile_definitions(d3native PRIVATE _CRT_SECURE_NO_WARNINGS)
endif()

get_target_property(GODOTCPP_SUFFIX godot-cpp GODOTCPP_SUFFIX)
set(OUTPUT_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../bin/")
set_target_properties(d3native PROPERTIES
    CXX_STANDARD 17
    CXX_EXTENSIONS OFF
    POSITION_INDEPENDENT_CODE ON
    LIBRARY_OUTPUT_DIRECTORY "$<1:${OUTPUT_DIR}>"
    RUNTIME_OUTPUT_DIRECTORY "$<1:${OUTPUT_DIR}>"
    PDB_OUTPUT_DIRECTORY "$<1:${OUTPUT_DIR}>"
    PREFIX "lib"
    OUTPUT_NAME "d3native${GODOTCPP_SUFFIX}"
)


# d3read: the reader without Godot, for checks on a whole game folder (cmake --build ... --target d3read)
add_executable(d3read EXCLUDE_FROM_ALL tools/d3read.cpp
    src/d3/inflate.cpp src/d3/cpk.cpp src/d3/mpq.cpp src/d3/casc.cpp src/d3/decompress.cpp src/d3/game_folder.cpp src/d3/texture.cpp src/d3/toc.cpp src/d3/appearance.cpp
    src/d3/animation.cpp src/d3/world.cpp src/d3/light.cpp src/d3/particle.cpp
    src/d3/navigation.cpp src/d3/collision.cpp)
target_include_directories(d3read PRIVATE src)
set_target_properties(d3read PROPERTIES CXX_STANDARD 17)
if(MSVC)
    target_compile_options(d3read PRIVATE /utf-8)
    target_compile_definitions(d3read PRIVATE _CRT_SECURE_NO_WARNINGS)
endif()
