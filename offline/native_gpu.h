// Switch 2 GPU health, shared by the text (ns2text) and image (ns2image)
// bridges. Both models run on one ggml, so a lost Vulkan device is lost for
// both. Every decision comes from native_gpu_policy_table.h, generated from
// the proved Policy.bend (laws in LAWS.bend); this file only applies it.
//
//  - Submissions are bounded (GGML_VK_MAX_SUBMIT_MFLOP, ggml-vulkan-submit.patch)
//    so no GPU work overruns OunceVK's 1000 ms channel timeout.
//  - A per-build record on the SD card (models/gpu-state) counts GPU attempts
//    that started but never finished, and remembers a GPU fault. It is written
//    before GPU work starts, so a crash or hang during that work is counted on
//    the next launch even though this process never returns.
//  - A request that faults on the GPU is answered again on the CPU, once.
#pragma once
#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <sys/stat.h>
#include "ggml-backend.h"
#include "native_gpu_policy_table.h"

// Newlib (Switch 2) hides setenv under strict -std=c++17; same POSIX signature.
extern "C" int setenv(const char *, const char *, int);

#ifndef NS2_GPU_BUILD
#define NS2_GPU_BUILD "dev"
#endif

struct Ns2GpuState { int failed; int unfinished; };

inline std::mutex ns2_gpu_mutex;
// A fault seen by this process (also recorded on the card).
inline std::atomic<bool> ns2_gpu_faulted{false};

inline const char *ns2_gpu_state_path() {
 const char *e = std::getenv("NS2_GPU_STATE"); // host tests only
 return e && *e ? e : "sdmc:/switch/gen1recomp/models/gpu-state";
}

inline bool ns2_file_exists(const char *path) {
 struct stat st;
 return path && stat(path, &st) == 0 && S_ISREG(st.st_mode);
}

// Bounded GPU work. Must run before ggml-vulkan creates its device; existing
// values (set by a developer) are kept.
inline void ns2_gpu_env() {
 char cap[32];
 std::snprintf(cap, sizeof cap, "%u", NS2_GPU_SUBMIT_CAP_MFLOP);
 setenv("GGML_VK_MAX_SUBMIT_MFLOP", cap, 0);
}

// A record of another build (or none, or an unreadable one) is a fresh start.
inline Ns2GpuState ns2_gpu_read() {
 Ns2GpuState s{0, 0};
 FILE *f = std::fopen(ns2_gpu_state_path(), "rb");
 if (!f) return s;
 char buf[256] = {0};
 size_t n = std::fread(buf, 1, sizeof buf - 1, f);
 std::fclose(f);
 buf[n] = 0;
 char build[128] = {0};
 int failed = 0, unfinished = 0;
 if (std::sscanf(buf, "build=%127s failed=%d unfinished=%d", build, &failed, &unfinished) == 3 &&
     std::strcmp(build, NS2_GPU_BUILD) == 0) {
  s.failed = failed ? 1 : 0;
  s.unfinished = unfinished < 0 ? 0 : unfinished > 3 ? 3 : unfinished;
 }
 return s;
}

inline void ns2_gpu_write(const Ns2GpuState &s) {
 FILE *f = std::fopen(ns2_gpu_state_path(), "wb");
 if (!f) return;
 std::fprintf(f, "build=%s failed=%d unfinished=%d\n", NS2_GPU_BUILD, s.failed, s.unfinished);
 std::fflush(f);
 std::fclose(f);
}

// Records a GPU event (gpu_next in Policy.bend) and returns the new state.
inline Ns2GpuState ns2_gpu_event(int event) {
 std::lock_guard<std::mutex> lock(ns2_gpu_mutex);
 Ns2GpuState s = ns2_gpu_read();
 Ns2GpuState next{ns2_gpu_next_failed[s.failed][s.unfinished][event],
                  ns2_gpu_next_unfinished[s.failed][s.unfinished][event]};
 if (event == NS2_EV_FAULT) ns2_gpu_faulted = true;
 if (next.failed != s.failed || next.unfinished != s.unfinished) ns2_gpu_write(next);
 if (event == NS2_EV_FAULT)
  std::fprintf(stderr, "[ns2gpu] GPU fault recorded; this build now uses the CPU\n");
 return next;
}

// Whether Vulkan lists a GPU. ggml reports a unified-memory GPU (the Switch 2's,
// NVK says VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU) as IGPU, not GPU; checking
// GPU alone sent the console straight to the CPU while a desktop card passed.
inline bool ns2_gpu_present() {
 return ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_GPU) != nullptr ||
        ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_IGPU) != nullptr;
}

// The device a model should load on (device in Policy.bend). manual_marker is
// the model's own *.cpu-only file; present says whether Vulkan lists a GPU.
inline int ns2_gpu_device(const char *manual_marker, bool present) {
 std::lock_guard<std::mutex> lock(ns2_gpu_mutex);
 Ns2GpuState s = ns2_gpu_read();
 const int failed = (s.failed || ns2_gpu_faulted) ? 1 : 0;
 return ns2_gpu_device_table[ns2_file_exists(manual_marker) ? 1 : 0][present ? 1 : 0][failed][s.unfinished];
}
