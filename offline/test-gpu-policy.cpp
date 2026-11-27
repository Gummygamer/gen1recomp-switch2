// Host test: native_gpu.h applies the proved GPU policy and keeps its record
// per build. g++ -std=c++17 -I. -I<stable-diffusion.cpp>/ggml/include test-gpu-policy.cpp -o /tmp/t && /tmp/t <dir>
#include <cassert>
#include <cstdio>
#include <string>
#include "native_gpu.h"
static std::string dir;
static void put(const char *name, const char *text) {
 FILE *f = std::fopen((dir + "/" + name).c_str(), "wb"); std::fputs(text, f); std::fclose(f);
}
int main(int argc, char **argv) {
 assert(argc == 2); dir = argv[1];
 const std::string state = dir + "/gpu-state", marker = dir + "/model.cpu-only";
 setenv("NS2_GPU_STATE", state.c_str(), 1);
 std::remove(state.c_str()); std::remove(marker.c_str());
 // Fresh build: GPU; no GPU listed: CPU.
 assert(ns2_gpu_device(marker.c_str(), true) == NS2_DEV_GPU);
 assert(ns2_gpu_device(marker.c_str(), false) == NS2_DEV_CPU);
 // Two interrupted attempts still try the GPU; the third gives up.
 ns2_gpu_event(NS2_EV_START); ns2_gpu_event(NS2_EV_START);
 assert(ns2_gpu_device(marker.c_str(), true) == NS2_DEV_GPU);
 ns2_gpu_event(NS2_EV_START);
 assert(ns2_gpu_device(marker.c_str(), true) == NS2_DEV_CPU);
 // A finished attempt clears the count.
 ns2_gpu_event(NS2_EV_FINISH);
 assert(ns2_gpu_device(marker.c_str(), true) == NS2_DEV_GPU);
 Ns2GpuState s = ns2_gpu_read(); assert(s.failed == 0 && s.unfinished == 0);
 // A manual marker always means CPU.
 put("model.cpu-only", "manual\n");
 assert(ns2_gpu_device(marker.c_str(), true) == NS2_DEV_CPU);
 std::remove(marker.c_str());
 // A record from another build is ignored.
 put("gpu-state", "build=someoneelse failed=1 unfinished=3\n");
 assert(ns2_gpu_device(marker.c_str(), true) == NS2_DEV_GPU);
 // A fault is permanent for this build, on the card and in this process.
 ns2_gpu_event(NS2_EV_START); ns2_gpu_event(NS2_EV_FAULT); ns2_gpu_event(NS2_EV_FINISH);
 s = ns2_gpu_read(); assert(s.failed == 1);
 assert(ns2_gpu_device(marker.c_str(), true) == NS2_DEV_CPU);
 std::remove(state.c_str());
 assert(ns2_gpu_device(marker.c_str(), true) == NS2_DEV_CPU); // process remembers
 // The bridges' retry decision.
 assert(ns2_gpu_after[NS2_DEV_GPU][1] == NS2_ACT_RETRY_CPU);
 assert(ns2_gpu_after[NS2_DEV_CPU][1] == NS2_ACT_FAIL);
 assert(ns2_gpu_after[NS2_DEV_GPU][0] == NS2_ACT_DONE);
 // Bounded submissions are requested unless a developer set a value.
 unsetenv("GGML_VK_MAX_SUBMIT_MFLOP"); ns2_gpu_env();
 assert(std::string(getenv("GGML_VK_MAX_SUBMIT_MFLOP")) == "8000");
 setenv("GGML_VK_MAX_SUBMIT_MFLOP", "5", 1); ns2_gpu_env();
 assert(std::string(getenv("GGML_VK_MAX_SUBMIT_MFLOP")) == "5");
 std::puts("GPU health follows the proved policy");
}
