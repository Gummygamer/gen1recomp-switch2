# Host toolchain for ggml's vulkan-shaders-gen: switch2vars.sh exports
# Switch 2 compiler flags (-mtp=soft, ...) that the host gcc rejects.
set(CMAKE_C_COMPILER /usr/bin/gcc)
set(CMAKE_CXX_COMPILER /usr/bin/g++)
foreach(var CFLAGS CXXFLAGS CPPFLAGS LDFLAGS)
  unset(ENV{${var}})
endforeach()
