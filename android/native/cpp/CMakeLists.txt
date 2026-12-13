cmake_minimum_required(VERSION 3.18.1)

project(ai_sub_engine LANGUAGES C CXX)

set(CMAKE_C_STANDARD 11)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# Whisper + GGML core static library
add_library(whisper_core STATIC
    third_party/whisper_cpp/ggml.c
    third_party/whisper_cpp/whisper.cpp
)

target_include_directories(whisper_core PUBLIC
    ${CMAKE_CURRENT_SOURCE_DIR}/third_party/whisper_cpp
)

# Main native engine shared library
add_library(ai_sub_engine SHARED
    audio/audio_processor.cpp
    inference/whisper_engine_native.cpp
    src/ai_sub_engine_c_api.cpp
)

target_include_directories(ai_sub_engine PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/include
    ${CMAKE_CURRENT_SOURCE_DIR}/third_party/whisper_cpp
)

if(ANDROID)
    if(${ANDROID_ABI} STREQUAL "arm64-v8a")
        target_compile_options(whisper_core PRIVATE -march=armv8.2-a+fp16)
        target_compile_options(ai_sub_engine PRIVATE -march=armv8.2-a+fp16)
    elseif(${ANDROID_ABI} STREQUAL "armeabi-v7a")
        target_compile_options(whisper_core PRIVATE -mfpu=neon-vfpv4)
        target_compile_options(ai_sub_engine PRIVATE -mfpu=neon-vfpv4)
    endif()
endif()

set(COMMON_OPT_FLAGS
    -O3
    -ffunction-sections
    -fdata-sections
    -fvisibility=hidden
    -Wno-unused-function
    -Wno-deprecated-declarations
)

target_compile_options(whisper_core PRIVATE ${COMMON_OPT_FLAGS})
target_compile_options(ai_sub_engine PRIVATE ${COMMON_OPT_FLAGS} -fvisibility-inlines-hidden)

target_link_options(ai_sub_engine PRIVATE
    -Wl,--gc-sections
    -Wl,--exclude-libs,ALL
)

find_library(log-lib log)

target_link_libraries(ai_sub_engine PRIVATE
    whisper_core
    ${CMAKE_THREAD_LIBS_INIT}
    ${log-lib}
    m
)
