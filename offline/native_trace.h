// Stage log for the on-device model bridges (ns2text, ns2image). Each line
// carries seconds since the first trace and the heap still free, so a
// console crash with no error still shows the last stage reached and how
// close memory was to the limit. stderr goes to switch2-runtime.log
// (runtime.patch); each line is fsync'd so it is on the card before the next
// step starts, even if the console then dies.
// Process "used memory" (svcGetInfo) is useless here: it counts the whole
// heap the loader hands over (9144 of 9148 MB at startup), so the heap's own
// free count (libounce mimalloc, switch2/memory/heap.h) is logged instead.
#pragma once
#include <chrono>
#include <cstdarg>
#include <cstdio>
#include <unistd.h>
#if defined(__SWITCH2__)
extern "C" {
#include <switch2/memory/heap.h>
}
#endif

inline void ns2_trace(const char *tag, const char *fmt, ...) {
 using clock = std::chrono::steady_clock;
 static const clock::time_point start = clock::now();
 const double t = std::chrono::duration<double>(clock::now() - start).count();
 char memory[64] = "";
#if defined(__SWITCH2__)
 std::snprintf(memory, sizeof memory, " heap free=%llu/%lluMB",
               (unsigned long long)(heapGetFreeSize() >> 20),
               (unsigned long long)(heapGetTotalSize() >> 20));
#endif
 char text[384];
 va_list args;
 va_start(args, fmt);
 std::vsnprintf(text, sizeof text, fmt, args);
 va_end(args);
 std::fprintf(stderr, "[%s %.1fs%s] %s\n", tag, t, memory, text);
 std::fflush(stderr);
 fsync(STDERR_FILENO);
}
