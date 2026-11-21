# Include at the end of LOVE's CMakeLists when enabling local image inference.
# NS2_IMAGE_SOURCE: pinned stable-diffusion.cpp checkout.
# NS2_OFFLINE_SOURCE: this directory.
if(NOT NS2_IMAGE_SOURCE OR NOT NS2_OFFLINE_SOURCE)
  message(FATAL_ERROR "Set NS2_IMAGE_SOURCE and NS2_OFFLINE_SOURCE")
endif()
set(SD_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(SD_WEBP OFF CACHE BOOL "" FORCE)
set(SD_WEBM OFF CACHE BOOL "" FORCE)
set(GGML_OPENMP OFF CACHE BOOL "" FORCE)
set(GGML_NATIVE OFF CACHE BOOL "" FORCE)
set(GGML_BACKEND_DL OFF CACHE BOOL "" FORCE)
set(GGML_CPU_ARM_ARCH armv8-a CACHE STRING "" FORCE)
include("${NS2_OFFLINE_SOURCE}/object-names.cmake")
include_directories("${NS2_OFFLINE_SOURCE}/compat")
if(NS2_IMAGE_BUILD)
  add_library(stable-diffusion INTERFACE)
  target_link_libraries(stable-diffusion INTERFACE
    "${NS2_IMAGE_BUILD}/libstable-diffusion.a"
    "${NS2_IMAGE_BUILD}/ggml/src/libggml.a"
    "${NS2_IMAGE_BUILD}/ggml/src/libggml-cpu.a"
    "${NS2_IMAGE_BUILD}/ggml/src/libggml-base.a")
else()
  add_subdirectory("${NS2_IMAGE_SOURCE}" "${CMAKE_BINARY_DIR}/image")
endif()
target_sources(${LOVE_LIB_NAME} PRIVATE "${NS2_OFFLINE_SOURCE}/native_image.cpp")
target_include_directories(${LOVE_LIB_NAME} PRIVATE "${NS2_IMAGE_SOURCE}/include")
target_link_libraries(${LOVE_LIB_NAME} stable-diffusion)
