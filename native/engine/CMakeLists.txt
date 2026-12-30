cmake_minimum_required(VERSION 3.16)
project(soundslice_engine VERSION 0.1.0 LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

option(SOUNDSLICE_ENABLE_JUCE "Enable JUCE 8 audio backend (Oboe on Android, Core Audio on iOS)" OFF)
option(SOUNDSLICE_ENABLE_LAME "Enable LAME MP3 encoder (verify LGPL duties before shipping)" OFF)
option(SOUNDSLICE_BUILD_TESTS "Build C++ unit and audio regression tests" ON)
option(SOUNDSLICE_BUILD_SHARED "Build shared library for dart:ffi" ON)

set(ENGINE_HEADERS
    include/soundslice/soundslice_engine.h
    include/soundslice/types.hpp
    include/soundslice/lock_free_queue.hpp
    include/soundslice/json_min.hpp
    include/soundslice/dsp.hpp
    include/soundslice/audio_io.hpp
    include/soundslice/project_store.hpp
    include/soundslice/engine.hpp
)

set(ENGINE_SOURCES
    src/dsp/effects.cpp
    src/dsp/time_pitch.cpp
    src/io/wav_io.cpp
    src/io/peak_cache.cpp
    src/project_store.cpp
    src/engine.cpp
    src/c_api.cpp
)

if(SOUNDSLICE_BUILD_SHARED)
    add_library(soundslice_engine SHARED ${ENGINE_SOURCES} ${ENGINE_HEADERS})
else()
    add_library(soundslice_engine STATIC ${ENGINE_SOURCES} ${ENGINE_HEADERS})
endif()

target_include_directories(soundslice_engine
    PUBLIC
        $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>
        $<INSTALL_INTERFACE:include>
)

target_compile_definitions(soundslice_engine
    PRIVATE
        SOUNDSLICE_BUILDING_DLL=1
        $<$<BOOL:${SOUNDSLICE_ENABLE_JUCE}>:SOUNDSLICE_HAS_JUCE=1>
        $<$<BOOL:${SOUNDSLICE_ENABLE_LAME}>:SOUNDSLICE_HAS_LAME=1>
)

if(MSVC)
    target_compile_options(soundslice_engine PRIVATE /W4 /O2)
else()
    target_compile_options(soundslice_engine PRIVATE -Wall -Wextra -Wpedantic)
endif()

# Enforce 16 KB page-size alignment on Android (Google Play requirement for API 36+)
if(ANDROID)
    target_link_options(soundslice_engine PRIVATE "-Wl,-z,max-page-size=16384")
    find_library(LOG_LIB log)
    if(LOG_LIB)
        target_link_libraries(soundslice_engine PRIVATE ${LOG_LIB})
    endif()
endif()

# Optional JUCE 8 / Oboe / Core Audio hook
if(SOUNDSLICE_ENABLE_JUCE)
    message(STATUS "SOUNDSLICE_ENABLE_JUCE=ON: expecting JUCE_DIR to be configured")
    if(DEFINED JUCE_DIR)
        add_subdirectory(${JUCE_DIR} ${CMAKE_BINARY_DIR}/juce)
        target_link_libraries(soundslice_engine PRIVATE
            juce::juce_audio_basics
            juce::juce_audio_devices
            juce::juce_audio_formats
            juce::juce_audio_processors
            juce::juce_dsp
        )
    else()
        message(WARNING "JUCE_DIR not set; falling back to headless portable engine.")
    endif()
endif()

if(SOUNDSLICE_ENABLE_LAME)
    message(STATUS "SOUNDSLICE_ENABLE_LAME=ON: linking libmp3lame (ensure LGPL attribution & dynamic linking on iOS)")
    target_link_libraries(soundslice_engine PRIVATE mp3lame)
endif()

find_package(Threads REQUIRED)
target_link_libraries(soundslice_engine PRIVATE Threads::Threads)

if(UNIX AND NOT APPLE)
    target_link_libraries(soundslice_engine PRIVATE m)
endif()

if(SOUNDSLICE_BUILD_TESTS)
    enable_testing()
    add_executable(soundslice_engine_tests tests/engine_tests.cpp)
    target_link_libraries(soundslice_engine_tests PRIVATE soundslice_engine)
    add_test(NAME soundslice_engine_tests COMMAND soundslice_engine_tests)
endif()
