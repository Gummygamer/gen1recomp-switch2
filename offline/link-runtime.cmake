# Include at the end of LOVE's CMakeLists when enabling the AI bridges.
# NS2_AI_REMOTE: ns2text/ns2image are network clients of the PC gateway
# (native_remote.cpp, ai-server/ns2ai.py); no model code is linked.
if(NS2_AI_REMOTE)
  target_sources(${LOVE_LIB_NAME} PRIVATE "${NS2_OFFLINE_SOURCE}/native_remote.cpp")
  target_include_directories(${LOVE_LIB_NAME} PRIVATE "${NS2_OFFLINE_SOURCE}")
  if(TARGET ${LOVE_EXE_NAME})
    target_link_options(${LOVE_EXE_NAME} PRIVATE
      "-Wl,--wrap=svcBreak" "-Wl,--wrap=diagAbortWithResult"
      "-Wl,--wrap=fatalThrow" "-Wl,--wrap=svcExitProcess")
  endif()
  return()
endif()
# On-device models (build-linked.sh):
# NS2_IMAGE_SOURCE: pinned stable-diffusion.cpp checkout.
# NS2_OFFLINE_SOURCE: this directory.
# NS2_TEXT_SOURCE / NS2_TEXT_BUILD: pinned Dory llama.cpp fork and its
# build-native-text.sh output (libllama on the image engine's ggml).
if(NOT NS2_IMAGE_SOURCE OR NOT NS2_OFFLINE_SOURCE)
  message(FATAL_ERROR "Set NS2_IMAGE_SOURCE and NS2_OFFLINE_SOURCE")
endif()
set(SD_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(SD_WEBP OFF CACHE BOOL "" FORCE)
set(SD_WEBM OFF CACHE BOOL "" FORCE)
set(GGML_OPENMP OFF CACHE BOOL "" FORCE)
set(GGML_NATIVE OFF CACHE BOOL "" FORCE)
set(GGML_BACKEND_DL OFF CACHE BOOL "" FORCE)
set(GGML_CPU_ARM_ARCH armv8.2-a+dotprod+fp16 CACHE STRING "" FORCE)
include("${NS2_OFFLINE_SOURCE}/object-names.cmake")
include_directories("${NS2_OFFLINE_SOURCE}/compat")
if(NS2_IMAGE_BUILD)
  add_library(stable-diffusion INTERFACE)
  # An IMAGE_GPU=1 build adds ggml-vulkan; its vk* symbols come from OunceVK's
  # libEGL.a, which LOVE already links (it contains the Vulkan driver too).
  set(NS2_IMAGE_GPU_LIB "${NS2_IMAGE_BUILD}/ggml/src/ggml-vulkan/libggml-vulkan.a")
  if(NOT EXISTS "${NS2_IMAGE_GPU_LIB}")
    set(NS2_IMAGE_GPU_LIB "")
  endif()
  target_link_libraries(stable-diffusion INTERFACE
    "${NS2_IMAGE_BUILD}/libstable-diffusion.a"
    "${NS2_IMAGE_BUILD}/ggml/src/libggml.a"
    ${NS2_IMAGE_GPU_LIB}
    "${NS2_IMAGE_BUILD}/ggml/src/libggml-cpu.a"
    "${NS2_IMAGE_BUILD}/ggml/src/libggml-base.a")
else()
  add_subdirectory("${NS2_IMAGE_SOURCE}" "${CMAKE_BINARY_DIR}/image")
endif()
# One GPU-health build id for both bridges (gpu-build.sh, native_gpu.h).
if(NOT NS2_GPU_BUILD)
  message(FATAL_ERROR "Set NS2_GPU_BUILD (source offline/gpu-build.sh)")
endif()
target_sources(${LOVE_LIB_NAME} PRIVATE "${NS2_OFFLINE_SOURCE}/native_image.cpp")
target_include_directories(${LOVE_LIB_NAME} PRIVATE "${NS2_IMAGE_SOURCE}/include" "${NS2_OFFLINE_SOURCE}")
set_source_files_properties("${NS2_OFFLINE_SOURCE}/native_image.cpp" PROPERTIES
  COMPILE_DEFINITIONS "NS2_GPU_BUILD=\"${NS2_GPU_BUILD}\""
  INCLUDE_DIRECTORIES "${NS2_IMAGE_SOURCE}/ggml/include")
if(NOT NS2_TEXT_SOURCE OR NOT NS2_TEXT_BUILD)
  message(FATAL_ERROR "Set NS2_TEXT_SOURCE and NS2_TEXT_BUILD (native_text.cpp owns the shared model slot)")
endif()
# The text bridge links before ggml: libllama resolves against the same ggml.
target_sources(${LOVE_LIB_NAME} PRIVATE "${NS2_OFFLINE_SOURCE}/native_text.cpp")
set_source_files_properties("${NS2_OFFLINE_SOURCE}/native_text.cpp" PROPERTIES
  COMPILE_DEFINITIONS "GGML_MAX_NAME=160;NS2_GPU_BUILD=\"${NS2_GPU_BUILD}\""
  INCLUDE_DIRECTORIES "${NS2_TEXT_SOURCE}/include;${NS2_IMAGE_SOURCE}/ggml/include")
target_link_libraries(${LOVE_LIB_NAME} "${NS2_TEXT_BUILD}/build/src/libllama.a" stable-diffusion)
# Crash reporting (native_crash.h): every way libounce, OunceVK and the
# libraries close the process (svcBreak, diagAbortWithResult, fatalThrow,
# svcExitProcess) is routed through a logging wrapper first.
if(TARGET ${LOVE_EXE_NAME})
  target_link_options(${LOVE_EXE_NAME} PRIVATE
    "-Wl,--wrap=svcBreak" "-Wl,--wrap=diagAbortWithResult"
    "-Wl,--wrap=fatalThrow" "-Wl,--wrap=svcExitProcess")
endif()
