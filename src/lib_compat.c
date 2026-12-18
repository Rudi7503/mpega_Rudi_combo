/* lib_compat.c - AmigaOS -nostartfiles library-safe allocator & libc helpers */
#include <exec/types.h>
#include <exec/memory.h>
#include <proto/exec.h>
#include <stddef.h>
#include <stdint.h>

extern void *memcpy(void *dst, const void *src, size_t n);
extern void *memset(void *dst, int c, size_t n);

typedef struct {
    uint32_t size;
    uint32_t pad;
} AllocHdr;

void *malloc(size_t size)
{
    if (size == 0) size = 1;
    uint32_t total = (uint32_t)size + (uint32_t)sizeof(AllocHdr);
    AllocHdr *h = (AllocHdr *)AllocVec(total, MEMF_ANY);
    if (!h) return NULL;
    h->size = (uint32_t)size;
    h->pad = 0x4D414C43U;
    return (void *)(h + 1);
}

void *calloc(size_t nmemb, size_t size)
{
    size_t total = nmemb * size;
    if (total == 0) total = 1;
    uint32_t alloc_sz = (uint32_t)total + (uint32_t)sizeof(AllocHdr);
    AllocHdr *h = (AllocHdr *)AllocVec(alloc_sz, MEMF_ANY | MEMF_CLEAR);
    if (!h) return NULL;
    h->size = (uint32_t)total;
    h->pad = 0x4D414C43U;
    return (void *)(h + 1);
}

void free(void *ptr)
{
    if (!ptr) return;
    AllocHdr *h = ((AllocHdr *)ptr) - 1;
    FreeVec(h);
}

void *realloc(void *ptr, size_t size)
{
    if (!ptr) return malloc(size);
    if (size == 0) { free(ptr); return NULL; }
    AllocHdr *h = ((AllocHdr *)ptr) - 1;
    if (size <= h->size) return ptr;
    void *np = malloc(size);
    if (!np) return NULL;
    memcpy(np, ptr, h->size);
    FreeVec(h);
    return np;
}

int memcmp(const void *s1, const void *s2, size_t n)
{
    const uint8_t *a = (const uint8_t *)s1;
    const uint8_t *b = (const uint8_t *)s2;
    size_t i;
    for (i = 0; i < n; i++) {
        if (a[i] != b[i]) return (int)a[i] - (int)b[i];
    }
    return 0;
}

int abs(int x)
{
    return (x < 0) ? -x : x;
}

void *memmove(void *dst, const void *src, size_t n)
{
    uint8_t *d = (uint8_t *)dst;
    const uint8_t *s = (const uint8_t *)src;
    if (d == s || n == 0) return dst;
    if (d < s) {
        while (n--) *d++ = *s++;
    } else {
        d += n;
        s += n;
        while (n--) *--d = *--s;
    }
    return dst;
}

void abort(void)
{
    for (;;) {}
}

void exit(int code)
{
    (void)code;
    for (;;) {}
}
