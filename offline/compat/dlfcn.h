#pragma once
// Console CPU backends are statically linked. Dynamic loading is unsupported,
// and must fail explicitly rather than claim a backend was loaded.
#define RTLD_NOW 0
#define RTLD_LOCAL 0
static inline void *dlopen(const char *, int) { return 0; }
static inline void *dlsym(void *, const char *) { return 0; }
static inline int dlclose(void *) { return -1; }
static inline char *dlerror(void) { static char e[]="Dynamic loading unavailable on Switch 2"; return e; }
