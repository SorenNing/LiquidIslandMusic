#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct LIBackboardRoute {
    uint32_t slot;
    bool isDark;
} LIBackboardRoute;

typedef struct LIBackboardRenderLayout {
    ptrdiff_t filterAtomOffset;
    ptrdiff_t sourceTextureOffset;
    ptrdiff_t destinationTextureOffset;
    ptrdiff_t contextDestinationOffset;
    ptrdiff_t commandBufferOffset;
} LIBackboardRenderLayout;

typedef void (*LIGaussianRender13Fn)(
    void *self, void *filter, uintptr_t opaque2, void *context, float opacity,
    void *sourceSurface, float scale, uintptr_t flags,
    uintptr_t opaque6, uintptr_t opaque7, uintptr_t opaque8);

typedef void (*LIGaussianRender14Fn)(
    void *self, void *filter, uintptr_t opaque2, void *context, float opacity,
    void *sourceSurface, float scale, double opaqueD2,
    uintptr_t opaque5, uintptr_t opaque6, uintptr_t opaque7);

typedef void (*LIBackboardStopEncodersFn)(void *context);
typedef bool (*LIBackboardLookupRouteFn)(uint32_t atom, LIBackboardRoute *outRoute);

typedef struct LIBackboardRenderBindings {
    LIBackboardRenderLayout layout;
    LIGaussianRender13Fn previousRender13;
    LIGaussianRender14Fn previousRender14;
    LIBackboardStopEncodersFn stopEncoders;
    LIBackboardLookupRouteFn lookupRoute;
} LIBackboardRenderBindings;

LIBackboardRenderLayout LIBackboardLayoutForOS(unsigned major, ptrdiff_t commandBufferOffset);
bool LIBackboardRenderConfigure(const LIBackboardRenderBindings *bindings);
void LIBackboardRender13(void *self, void *filter, uintptr_t opaque2, void *context,
                         float opacity, void *sourceSurface, float scale, uintptr_t flags,
                         uintptr_t opaque6, uintptr_t opaque7, uintptr_t opaque8);
void LIBackboardRender14(void *self, void *filter, uintptr_t opaque2, void *context,
                         float opacity, void *sourceSurface, float scale, double opaqueD2,
                         uintptr_t opaque5, uintptr_t opaque6, uintptr_t opaque7);
void LIBackboardRenderShutdown(void);

#ifdef __cplusplus
}
#endif
