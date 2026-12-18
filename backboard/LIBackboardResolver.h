#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef uint32_t (*LIInternAtomFn)(const char *name);
typedef void (*LIAddFilterFn)(uint32_t atom, const void *descriptor);
typedef void (*LIStopEncodersFn)(void *context);

typedef struct LIBackboardResolvedSymbols {
    LIInternAtomFn internAtom;
    LIAddFilterFn addFilter;
    LIStopEncodersFn stopEncoders;
    const void *gaussianDescriptor;
    const uintptr_t *gaussianVtable;
    const uintptr_t *filterTableSlot;
    int renderSlot;
    int edgeInfoSlot;
    ptrdiff_t commandBufferOffset;
} LIBackboardResolvedSymbols;

uintptr_t LIBackboardStripCode(uintptr_t p);
uintptr_t LIBackboardStripData(uintptr_t p);
void *LIBackboardMakeCallable(uintptr_t p);
bool LIBackboardResolveSymbols(LIBackboardResolvedSymbols *out, unsigned osMajor);
const char *LIBackboardResolverLastError(void);

#ifdef __cplusplus
}
#endif
