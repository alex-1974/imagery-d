/* Test-only linker observation, NOT a raster-d callback or production API. */
#include <stddef.h>
#include <stdlib.h>
static struct { void *p; size_t calls; } slots[32];
void watch_payload(void *p, size_t tag) {
    if (tag >= 32 || slots[tag].p || slots[tag].calls) abort();
    slots[tag].p = p;
}
size_t payload_frees(size_t tag) { return slots[tag].calls; }
void __real_free(void *);
void __wrap_free(void *p) {
    size_t tag = 32;
    if (p) for (size_t i = 0; i < 32; ++i)
        if (slots[i].p == p) { tag = i; slots[i].p = NULL; break; }
    __real_free(p);
    if (tag < 32) ++slots[tag].calls;
}
