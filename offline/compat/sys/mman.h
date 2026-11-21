#pragma once
#include <errno.h>
#include <stddef.h>
#include <sys/types.h>
// Native model loading explicitly disables mmap. Unsupported calls fail.
#define MAP_FAILED ((void *)-1)
#define MAP_PRIVATE 2
#define PROT_READ 1
#define PROT_WRITE 2
#define MADV_DONTNEED 4
#define POSIX_MADV_WILLNEED 3
static inline void *mmap(void *,size_t,int,int,int,off_t){errno=ENOSYS;return MAP_FAILED;}
static inline int munmap(void *,size_t){errno=ENOSYS;return -1;}
static inline int madvise(void *,size_t,int){errno=ENOSYS;return -1;}
static inline int posix_madvise(void *,size_t,int){return ENOSYS;}
