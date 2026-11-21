# Preserve source suffixes: ggml contains both ggml-cpu.c and ggml-cpu.cpp.
# Stripping suffixes silently drops one compilation under this toolchain.
set(CMAKE_C_OUTPUT_EXTENSION_REPLACE OFF)
set(CMAKE_CXX_OUTPUT_EXTENSION_REPLACE OFF)
