// Crash report for the Switch 2 runtime. A Dec 1 console run closed with
// "the software was closed because an error occurred" right after the sprite
// model started loading, with nothing in the log. libounce keeps libnx's
// user exception hook: with an exception stack defined, a CPU fault in any
// thread calls __libnx_exception_handler before the process is closed. This
// writes the fault, registers and a frame-pointer backtrace to stderr
// (switch2-runtime.log), as offsets from the module start so they resolve
// against love.elf with addr2line. Then the normal crash continues.
// A Dec 1 run still ended with no report: the process was closed by an
// abort, not a CPU fault (libounce's mimalloc aborts on a corrupted heap,
// writing its message only to the debug output). abort() is replaced too, so
// that path also logs who called it and a stack scan before the break.
// That build also logged nothing: the process was closed through neither.
// link-runtime.cmake now links with --wrap for svcBreak, diagAbortWithResult,
// fatalThrow and svcExitProcess (libounce's mutex, thread, applet and fatal
// paths, and anything in OunceVK, call those directly), so each logs its
// caller and a stack scan before the real call.
// Include from exactly one source file (it defines the hook symbols).
#pragma once
#if defined(__SWITCH2__)
#include <cstdio>
#include <unistd.h>
extern "C" {
#include <switch/types.h>
#include <switch/arm/thread_context.h>
#include <switch/kernel/svc.h>
}

extern "C" {
extern char __start__[];
extern char __rodata_start[];
alignas(16) u8 __nx_exception_stack[0x8000];
u64 __nx_exception_stack_size = sizeof(__nx_exception_stack);
}

static void ns2_crash_write(const char *text, int n) {
 if (n <= 0) return;
 // write(2) directly: the faulting thread may hold stdio's lock.
 (void)write(STDERR_FILENO, text, (size_t)n);
}

// Code addresses found on the stack from sp upward (return addresses among
// them, plus some stale values); works when frame pointers are omitted.
static void ns2_crash_scan(u64 sp) {
 const u64 base = (u64)__start__, code_end = (u64)__rodata_start;
 const u64 *word = (const u64 *)(sp & ~7ull);
 char line[96];
 int found = 0;
 for (int i = 0; i < 4096 && found < 40; i++) {
  const u64 v = word[i];
  if (v > base && v < code_end) {
   int n = std::snprintf(line, sizeof line, "[ns2crash] stack sp+0x%x: +0x%llx\n", i * 8, (unsigned long long)(v - base));
   ns2_crash_write(line, n);
   found++;
  }
 }
}

// Logs one closing path: its name, argument, caller and a stack scan.
static void ns2_crash_report(const char *what, unsigned long long arg, u64 caller) {
 const u64 base = (u64)__start__;
 u64 sp;
 __asm__ volatile("mov %0, sp" : "=r"(sp));
 char line[192];
 int n = std::snprintf(line, sizeof line, "\n[ns2crash] %s(0x%llx) called from 0x%llx (+0x%llx) sp=0x%llx module=0x%llx\n",
                       what, arg, (unsigned long long)caller, (unsigned long long)(caller - base),
                       (unsigned long long)sp, (unsigned long long)base);
 ns2_crash_write(line, n);
 ns2_crash_scan(sp);
 fsync(STDERR_FILENO);
}

extern "C" {
Result __real_svcBreak(u32 reason, uintptr_t address, uintptr_t size);
void __real_diagAbortWithResult(Result rc) __attribute__((noreturn));
void __real_fatalThrow(Result rc) __attribute__((noreturn));
void __real_svcExitProcess(void) __attribute__((noreturn));

__attribute__((noinline)) Result __wrap_svcBreak(u32 reason, uintptr_t address, uintptr_t size) {
 ns2_crash_report("svcBreak", reason, (u64)__builtin_extract_return_addr(__builtin_return_address(0)));
 return __real_svcBreak(reason, address, size);
}
__attribute__((noreturn, noinline)) void __wrap_diagAbortWithResult(Result rc) {
 ns2_crash_report("diagAbortWithResult", rc, (u64)__builtin_extract_return_addr(__builtin_return_address(0)));
 __real_diagAbortWithResult(rc);
}
__attribute__((noreturn, noinline)) void __wrap_fatalThrow(Result rc) {
 ns2_crash_report("fatalThrow", rc, (u64)__builtin_extract_return_addr(__builtin_return_address(0)));
 __real_fatalThrow(rc);
}
__attribute__((noreturn, noinline)) void __wrap_svcExitProcess(void) {
 ns2_crash_report("svcExitProcess", 0, (u64)__builtin_extract_return_addr(__builtin_return_address(0)));
 __real_svcExitProcess();
}
}

extern "C" __attribute__((noreturn, noinline)) void abort(void) {
 const u64 base = (u64)__start__;
 const u64 caller = (u64)__builtin_return_address(0);
 u64 sp;
 __asm__ volatile("mov %0, sp" : "=r"(sp));
 char line[160];
 int n = std::snprintf(line, sizeof line, "\n[ns2crash] abort() called from 0x%llx (+0x%llx) sp=0x%llx module=0x%llx\n",
                       (unsigned long long)caller, (unsigned long long)(caller - base),
                       (unsigned long long)sp, (unsigned long long)base);
 ns2_crash_write(line, n);
 ns2_crash_scan(sp);
 fsync(STDERR_FILENO);
 svcBreak(BreakReason_Panic, 0, 0);
 for (;;) {}
}

extern "C" void __libnx_exception_handler(ThreadExceptionDump *ctx) {
 const u64 base = (u64)__start__;
 auto off = [&](u64 a) -> long long { return (long long)(a - base); };
 char line[256];
 int n = std::snprintf(line, sizeof line,
  "\n[ns2crash] CPU exception desc=0x%x pc=0x%llx (+0x%llx) lr=0x%llx (+0x%llx) far=0x%llx sp=0x%llx module=0x%llx\n",
  ctx->error_desc, (unsigned long long)ctx->pc.x, (unsigned long long)off(ctx->pc.x),
  (unsigned long long)ctx->lr.x, (unsigned long long)off(ctx->lr.x),
  (unsigned long long)ctx->far.x, (unsigned long long)ctx->sp.x, (unsigned long long)base);
 ns2_crash_write(line, n);
 for (int i = 0; i < 29; i += 4) {
  n = 0;
  for (int j = i; j < i + 4 && j < 29; j++)
   n += std::snprintf(line + n, sizeof line - n, " x%d=0x%llx", j, (unsigned long long)ctx->cpu_gprs[j].x);
  line[n++] = '\n';
  ns2_crash_write(line, n);
 }
 // Frame-pointer chain: [fp] = caller's fp, [fp+8] = return address. Only
 // followed while it stays on this thread's stack above the faulting sp.
 u64 fp = ctx->fp.x;
 const u64 sp = ctx->sp.x;
 for (int depth = 0; depth < 24; depth++) {
  if (fp < sp || fp - sp > 0x400000 || (fp & 0xF)) break;
  const u64 *frame = (const u64 *)fp;
  const u64 ret = frame[1];
  n = std::snprintf(line, sizeof line, "[ns2crash] frame %d: 0x%llx (+0x%llx)\n", depth,
                    (unsigned long long)ret, (unsigned long long)off(ret));
  ns2_crash_write(line, n);
  if (frame[0] <= fp) break;
  fp = frame[0];
 }
 ns2_crash_scan(sp);
 fsync(STDERR_FILENO);
}
#endif
