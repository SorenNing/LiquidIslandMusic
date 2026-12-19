#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#import "LIIslandIPC.h"
#include "LIIslandSlots.h"

static bool LIUsedSlots[LI_ISLAND_MAX_SLOTS] = {};

static char LIBindingKey;
static char LILayerBindingKey;
static char LIBlackFillOriginalAlphaKey;
static char LIGainMapOriginalAlphaKey;
static char LIChromeOriginalAlphaKey;
static char LIBorderOriginalWidthKey;
static char LIPatchOriginalBgColorKey;
static char LIPatchOriginalLayerBgKey;
static char LIPatchOriginalOpaqueKey;
static char LIPatchOriginalLayerOpacityKey;
static char LISuppressedAlphaKey;
static char LIUpdatingAlphaKey;
static char LIOriginalHiddenKey;
static char LIViewLockKey;

static Ivar LIBlackFillIvar = NULL;
static Ivar LIGainMapIvar = NULL;
static Ivar LIDarkKeyLineIvar = NULL;
static Ivar LILightKeyLineIvar = NULL;
static Ivar LIShadowViewIvar = NULL;

@class LIIslandBinding;
@class LIIslandBackdropView;

// Forward declarations for all static helpers
static Class LIBackdropLayerClass(void);
static Class LIFilterClass(void);
static SEL LITypeSelector(void);
static SEL LIFilterWithTypeSelector(void);
static SEL LIGroupNameSelector(void);
static SEL LIContinuousCornerRadiusSelector(void);
static SEL LIElementViewControllerSelector(void);
static SEL LIElementViewProviderSelector(void);
static SEL LIElementIdentifierSelector(void);
static SEL LILayoutModeSelector(void);
static SEL LINotInCustomLayoutSelector(void);
static id LISendObject(id object, SEL selector);
static BOOL LISignature(Method method, unsigned count);
static BOOL LIIsNowPlayingContainer(UIView *container);
static BOOL LIIsExpandedNowPlaying(UIView *container);
static CGFloat LIReadLayerCornerRadius(CALayer *layer);
static CGFloat LIResolveCornerRadius(UIView *container, UIView *fill, UIView *gainMap);
static LIIslandBinding *LIAssociatedBinding(id object, const void *key);
static void LISetWeakBinding(id object, const void *key, LIIslandBinding *binding);
static NSArray<NSString *> *LIConfigurationKeys(void);
static NSMutableDictionary<NSString *, id> *LICopyConfiguration(CALayer *layer);
static void LIRestoreConfiguration(CALayer *layer, NSDictionary *configuration);
static void LISetIfChanged(CALayer *layer, NSString *key, id value);
static BOOL LIHasOwnFilters(NSArray *filters);
static BOOL LIApply(LIIslandBinding *binding, NSString *name, BOOL probe);
static void LIInstallLayerHook(void);
static void LIInstallAlphaLockForClass(Class cls);
static void LISetBackgroundTransparent(UIView *view, const void *origKey, BOOL transparent);
static BOOL LIIsNearBlackColor(UIColor *color);
static BOOL LIIsNearBlackCGColor(CGColorRef cg);
static void LISuppressLayerBorder(CALayer *layer, LIIslandBinding *binding);
static void LISuppressChromeView(UIView *view, LIIslandBinding *binding);
static void LISuppressChromeViews(UIView *container, UIView *fill, UIView *gainMap, LIIslandBinding *binding);
static void LIClearBlackPatchLayer(CALayer *layer, LIIslandBinding *binding, BOOL hideIfNearBlack);
static void LIClearWaveformLayers(UIView *waveformView, LIIslandBinding *binding);
static void LIClearBlackPatchView(UIView *view, LIIslandBinding *binding);
static void LIClearNowPlayingBlackPatchesWalk(UIView *view, UIView *backdropView, UIView *fill, UIView *gainMap,
                                              LIIslandBinding *binding, BOOL inWaveform, NSUInteger depth, NSUInteger *budget);
static void LIClearNowPlayingBlackPatches(UIView *container, UIView *fill, UIView *gainMap, LIIslandBinding *binding);
static void LIRestoreChromeAndPatches(LIIslandBinding *binding);
static uint64_t LIReadyState(void);
static NSHashTable<UIView *> *LISeen(void);
static void LIRestoreBinding(LIIslandBinding *binding);
static void LIRefreshContainer(UIView *container);
static void LITickAll(void);
static void LIInstallContainerHooks(void);
static void LIScanView(UIView *view, NSUInteger *budget);
static void LIWriteWaveformDiagOnce(UIView *waveformView);
static void LICleanMediaRemoteWaveformView(UIView *waveformView);
static void LIInstallMediaRemoteUIHooks(void);

static Class LIBackdropLayerClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"CABackdropLayer"); });
    return cls;
}

static Class LIFilterClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"CAFilter"); });
    return cls;
}

static SEL LITypeSelector(void) {
    static SEL sel;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sel = NSSelectorFromString(@"type"); });
    return sel;
}

static SEL LIFilterWithTypeSelector(void) {
    static SEL sel;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sel = NSSelectorFromString(@"filterWithType:"); });
    return sel;
}

static SEL LIGroupNameSelector(void) {
    static SEL sel;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sel = NSSelectorFromString(@"groupName"); });
    return sel;
}

static SEL LIContinuousCornerRadiusSelector(void) {
    static SEL sel;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sel = NSSelectorFromString(@"continuousCornerRadius"); });
    return sel;
}

static SEL LIElementViewControllerSelector(void) {
    static SEL sel;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sel = NSSelectorFromString(@"elementViewController"); });
    return sel;
}

static SEL LIElementViewProviderSelector(void) {
    static SEL sel;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sel = NSSelectorFromString(@"elementViewProvider"); });
    return sel;
}

static SEL LIElementIdentifierSelector(void) {
    static SEL sel;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sel = NSSelectorFromString(@"elementIdentifier"); });
    return sel;
}

static SEL LILayoutModeSelector(void) {
    static SEL sel;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sel = NSSelectorFromString(@"layoutMode"); });
    return sel;
}

static SEL LINotInCustomLayoutSelector(void) {
    static SEL sel;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sel = NSSelectorFromString(@"notInCustomLayoutOrTransitionFromCustomLayout"); });
    return sel;
}

static id LISendObject(id object, SEL selector) {
    if (!object || !selector || ![object respondsToSelector:selector]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}

static BOOL LISignature(Method method, unsigned count) {
    if (!method) return NO;
    return method_getNumberOfArguments(method) == count;
}

static BOOL LIIsNowPlayingContainer(UIView *container) {
    id controller = LISendObject(container, LIElementViewControllerSelector());
    id provider = LISendObject(controller, LIElementViewProviderSelector());
    id identifier = LISendObject(provider, LIElementIdentifierSelector());
    return [identifier isKindOfClass:NSString.class] &&
           [identifier isEqualToString:@"systemApertureElementIdentifierNowPlaying"];
}

static BOOL LIIsExpandedNowPlaying(UIView *container) {
    if (!container || !container.window || container.hidden) return NO;
    if (!LIIsNowPlayingContainer(container)) return NO;
    CGRect bounds = container.bounds;
    CGFloat w = CGRectGetWidth(bounds);
    CGFloat h = CGRectGetHeight(bounds);
    // Compact Dynamic Island Now Playing pill is ~125x36.7pt (or up to ~160x44pt with wide status).
    // Strictly require bounds beyond the compact pill so the pill never steals a backboard slot,
    // while both expand (frame 1 past pill) and collapse (until shrunk back to pill) stay glass.
    if (w <= 165.0 && h <= 52.0) return NO;
    if (w > 180.0 || h > 56.0) return YES;

    id controller = LISendObject(container, LIElementViewControllerSelector());
    if (controller) {
        SEL modeSel = LILayoutModeSelector();
        if ([controller respondsToSelector:modeSel]) {
            long long mode = ((long long (*)(id, SEL))objc_msgSend)(controller, modeSel);
            if (mode >= 3) return YES;
        }
        SEL notCustomSel = LINotInCustomLayoutSelector();
        if ([controller respondsToSelector:notCustomSel]) {
            BOOL notCustom = ((BOOL (*)(id, SEL))objc_msgSend)(controller, notCustomSel);
            if (!notCustom) return YES;
        }
    }
    return NO;
}

static CGFloat LIReadLayerCornerRadius(CALayer *layer) {
    if (!layer) return 0.0;
    SEL contSel = LIContinuousCornerRadiusSelector();
    if ([layer respondsToSelector:contSel]) {
        CGFloat r = ((CGFloat (*)(id, SEL))objc_msgSend)(layer, contSel);
        if (isfinite(r) && r > 0.5) return r;
    }
    CGFloat r = layer.cornerRadius;
    return (isfinite(r) && r > 0.5) ? r : 0.0;
}

static CGFloat LIResolveCornerRadius(UIView *container, UIView *fill, UIView *gainMap) {
    CGFloat r = LIReadLayerCornerRadius(fill.layer);
    if (r <= 0.5) r = LIReadLayerCornerRadius(container.layer);
    if (r <= 0.5) r = LIReadLayerCornerRadius(gainMap.layer);
    if (r <= 0.5) r = 44.0;
    CGFloat halfShort = fmin(CGRectGetWidth(container.bounds), CGRectGetHeight(container.bounds)) * 0.5;
    if (halfShort > 1.0 && r > halfShort) r = halfShort;
    return r;
}

@interface LIIslandBackdropView : UIView
@end

@implementation LIIslandBackdropView
+ (Class)layerClass {
    return LIBackdropLayerClass() ?: CALayer.class;
}
@end

@interface LIIslandBinding : NSObject
@property(nonatomic) uint32_t slot;
@property(nonatomic) int token;
@property(nonatomic) uint64_t packed;
@property(nonatomic) uint8_t variant;
@property(nonatomic) BOOL active;
@property(nonatomic) BOOL needsConfigSync;
@property(nonatomic) BOOL probe;
@property(nonatomic) BOOL applying;
@property(nonatomic, weak) UIView *container;
@property(nonatomic, strong) LIIslandBackdropView *backdropView;
@property(nonatomic, weak) CALayer *backdrop;
@property(nonatomic, copy) NSString *filterName;
@property(nonatomic, copy) NSString *groupName;
@property(nonatomic, strong) id cachedFilter;
@property(nonatomic, copy) NSArray *originalFilters;
@property(nonatomic, strong) NSMutableDictionary<NSString *, id> *originalConfiguration;
@property(nonatomic, strong) NSHashTable<UIView *> *suppressedChromeViews;
@property(nonatomic, strong) NSHashTable<CALayer *> *suppressedBorderLayers;
@property(nonatomic, strong) NSHashTable<UIView *> *clearedPatchViews;
@property(nonatomic, strong) NSHashTable<CALayer *> *clearedPatchLayers;
@end

@interface LIWeakBinding : NSObject
@property(nonatomic, weak) LIIslandBinding *binding;
@end

@implementation LIWeakBinding
@end

static LIIslandBinding *LIAssociatedBinding(id object, const void *key) {
    return ((LIWeakBinding *)objc_getAssociatedObject(object, key)).binding;
}

static void LISetWeakBinding(id object, const void *key, LIIslandBinding *binding) {
    if (!object) return;
    LIWeakBinding *box = binding ? [LIWeakBinding new] : nil;
    box.binding = binding;
    objc_setAssociatedObject(object, key, box, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static NSArray<NSString *> *LIConfigurationKeys(void) {
    static NSArray<NSString *> *keys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        keys = @[@"scale", @"enabled", @"groupName", @"groupNamespace",
                 @"usesGlobalGroupNamespace", @"layerUsesCoreImageFilters",
                 @"windowServerAware", @"ignoresScreenClip", @"marginWidth",
                 @"zoom", @"allowsInPlaceFiltering", @"reducesCaptureBitDepth",
                 @"zoomEnabled"];
    });
    return keys;
}

static NSMutableDictionary<NSString *, id> *LICopyConfiguration(CALayer *layer) {
    NSMutableDictionary<NSString *, id> *out = [NSMutableDictionary dictionaryWithCapacity:13];
    for (NSString *key in LIConfigurationKeys()) {
        @try { out[key] = [layer valueForKey:key] ?: NSNull.null; }
        @catch (__unused NSException *exception) {}
    }
    return out;
}

static void LIRestoreConfiguration(CALayer *layer, NSDictionary *configuration) {
    for (NSString *key in configuration) {
        @try {
            id value = configuration[key];
            [layer setValue:(value == NSNull.null ? nil : value) forKey:key];
        } @catch (__unused NSException *exception) {}
    }
}

@implementation LIIslandBinding
- (instancetype)init {
    self = [super init];
    if (self) {
        _slot = UINT32_MAX;
        _token = -1;
        _suppressedChromeViews = [NSHashTable weakObjectsHashTable];
        _suppressedBorderLayers = [NSHashTable weakObjectsHashTable];
        _clearedPatchViews = [NSHashTable weakObjectsHashTable];
        _clearedPatchLayers = [NSHashTable weakObjectsHashTable];
    }
    return self;
}

- (void)dealloc {
    int token = _token;
    uint32_t slot = _slot;
    CALayer *layer = _backdrop;
    NSArray *filters = _originalFilters;
    NSDictionary *configuration = _originalConfiguration;
    BOOL restore = _active;
    void (^cleanup)(void) = ^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [CATransaction setCompletionBlock:^{
            dispatch_async(dispatch_get_main_queue(), ^{
                if (slot < LI_ISLAND_MAX_SLOTS) {
                    LIIslandReleaseSlot(LIUsedSlots, LI_ISLAND_MAX_SLOTS, slot);
                }
            });
        }];
        if (token >= 0) {
            notify_set_state(token, 0);
            char name[128];
            snprintf(name, sizeof(name), LI_ISLAND_STATE_SLOT_PREFIX "%u", slot);
            notify_post(name);
            notify_cancel(token);
        }
        if (restore && layer && !LIAssociatedBinding(layer, &LILayerBindingKey)) {
            @try {
                layer.filters = filters;
                LIRestoreConfiguration(layer, configuration);
            } @catch (__unused NSException *exception) {}
        }
        [CATransaction commit];
    };
    if ([NSThread isMainThread]) cleanup();
    else dispatch_async(dispatch_get_main_queue(), cleanup);
}
@end

static void LISetIfChanged(CALayer *layer, NSString *key, id value) {
    @try {
        id old = [layer valueForKey:key];
        if ((old == value) || [old isEqual:value]) return;
        [layer setValue:value forKey:key];
    } @catch (__unused NSException *exception) {}
}

static IMP LIOriginalFilters, LIOriginalEnabled, LIOriginalScale;
static IMP LIOriginalIgnoresScreenClip, LIOriginalMarginWidth, LIOriginalZoom, LIOriginalAllowsInPlace;
static IMP LIOriginalGroupName, LIOriginalGroupNamespace, LIOriginalUsesGlobalGroupNamespace;

static BOOL LIHasOwnFilters(NSArray *filters) {
    if (filters.count != 1) return NO;
    @try {
        id type = [filters.firstObject valueForKey:@"type"];
        return [type isKindOfClass:NSString.class] && [type hasPrefix:@LI_ISLAND_FILTER_PREFIX];
    } @catch (__unused NSException *exception) { return NO; }
}

static BOOL LIApply(LIIslandBinding *binding, NSString *name, BOOL probe) {
    CALayer *layer = binding.backdrop;
    if (!layer || binding.applying || !name) return NO;
    if (binding.active && !binding.needsConfigSync && binding.probe == probe &&
        binding.cachedFilter && [binding.filterName isEqualToString:name]) {
        NSArray *existingFilters = layer.filters;
        BOOL filterIntact = existingFilters.count == 1 && existingFilters.firstObject == binding.cachedFilter;
        BOOL groupIntact = YES;
        SEL groupSel = LIGroupNameSelector();
        if ([layer respondsToSelector:groupSel]) {
            id currentGroup = ((id (*)(id, SEL))objc_msgSend)(layer, groupSel);
            groupIntact = [currentGroup isKindOfClass:NSString.class] &&
                          [currentGroup isEqualToString:binding.groupName];
        } else {
            @try {
                id currentGroup = [layer valueForKey:@"groupName"];
                groupIntact = [currentGroup isKindOfClass:NSString.class] &&
                              [currentGroup isEqualToString:binding.groupName];
            } @catch (__unused NSException *exception) {}
        }
        if (filterIntact && groupIntact) return YES;
        if (!groupIntact) binding.needsConfigSync = YES;
    }

    binding.applying = YES;
    BOOL success = NO;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    @try {
        if (binding.needsConfigSync) {
            LISetIfChanged(layer, @"enabled", @YES);
            LISetIfChanged(layer, @"scale", @1);
            LISetIfChanged(layer, @"ignoresScreenClip", @NO);
            LISetIfChanged(layer, @"marginWidth", @0);
            LISetIfChanged(layer, @"zoom", @0);
            LISetIfChanged(layer, @"allowsInPlaceFiltering", @NO);
            LISetIfChanged(layer, @"reducesCaptureBitDepth", @NO);
            LISetIfChanged(layer, @"zoomEnabled", @NO);
            LISetIfChanged(layer, @"usesGlobalGroupNamespace", @NO);
            LISetIfChanged(layer, @"layerUsesCoreImageFilters", @NO);
            LISetIfChanged(layer, @"windowServerAware", @NO);
            LISetIfChanged(layer, @"groupName", binding.groupName);
            LISetIfChanged(layer, @"groupNamespace", @"com.ning.liquidislandmusic.glass");
        }
        NSArray *filters = layer.filters;
        id current = filters.count == 1 ? filters.firstObject : nil;
        SEL type = LITypeSelector();
        BOOL matches = binding.probe == probe &&
            ((binding.cachedFilter && current == binding.cachedFilter) ||
             ([current respondsToSelector:type] &&
              [((id (*)(id, SEL))objc_msgSend)(current, type) isEqualToString:name]));
        if (!matches) {
            Class cls = LIFilterClass();
            SEL selector = LIFilterWithTypeSelector();
            id filter = [cls respondsToSelector:selector] ?
                ((id (*)(id, SEL, id))objc_msgSend)(cls, selector, name) : nil;
            if (filter) {
                if (probe) [filter setValue:@0.01 forKey:@"inputRadius"];
                layer.filters = @[filter];
                binding.cachedFilter = filter;
                matches = YES;
            }
        } else if (!binding.cachedFilter && current) {
            binding.cachedFilter = current;
        }
        if (matches) {
            binding.filterName = name;
            binding.probe = probe;
            binding.active = YES;
            binding.needsConfigSync = NO;
            success = YES;
        }
    } @catch (__unused NSException *exception) {}
    @finally {
        [CATransaction commit];
        binding.applying = NO;
    }
    return success;
}

static void LISetFilters(CALayer *layer, SEL command, NSArray *filters) {
    LIIslandBinding *binding = LIAssociatedBinding(layer, &LILayerBindingKey);
    if (NSThread.isMainThread && binding.active && !binding.applying &&
        binding.backdrop == layer && !LIHasOwnFilters(filters)) {
        binding.originalFilters = filters;
        return;
    }
    ((void (*)(id, SEL, id))LIOriginalFilters)(layer, command, filters);
    if (!binding.active || binding.applying || binding.backdrop != layer) return;
    if (!LIHasOwnFilters(filters)) {
        binding.originalFilters = filters;
        binding.cachedFilter = nil;
    }
    if (NSThread.isMainThread) LIApply(binding, binding.filterName, binding.probe);
    else {
        __weak LIIslandBinding *weakBinding = binding;
        dispatch_async(dispatch_get_main_queue(), ^{
            LIIslandBinding *live = weakBinding;
            if (live.active && LIAssociatedBinding(live.backdrop, &LILayerBindingKey) == live) {
                LIApply(live, live.filterName, live.probe);
            }
        });
    }
}

static void LISetEnabled(CALayer *layer, SEL command, BOOL enabled) {
    LIIslandBinding *binding = LIAssociatedBinding(layer, &LILayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer) {
        if (NSThread.isMainThread && !enabled) binding.originalConfiguration[@"enabled"] = @(enabled);
        ((void (*)(id, SEL, BOOL))LIOriginalEnabled)(layer, command, YES);
        return;
    }
    ((void (*)(id, SEL, BOOL))LIOriginalEnabled)(layer, command, enabled);
}

static void LISetScale(CALayer *layer, SEL command, double scale) {
    LIIslandBinding *binding = LIAssociatedBinding(layer, &LILayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer) {
        if (NSThread.isMainThread && fabs(scale - 1.0) > 0.0001) binding.originalConfiguration[@"scale"] = @(scale);
        ((void (*)(id, SEL, double))LIOriginalScale)(layer, command, 1.0);
        return;
    }
    ((void (*)(id, SEL, double))LIOriginalScale)(layer, command, scale);
}

static void LISetIgnoresScreenClip(CALayer *layer, SEL command, BOOL ignores) {
    LIIslandBinding *binding = LIAssociatedBinding(layer, &LILayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer) {
        if (NSThread.isMainThread && ignores) binding.originalConfiguration[@"ignoresScreenClip"] = @(ignores);
        ((void (*)(id, SEL, BOOL))LIOriginalIgnoresScreenClip)(layer, command, NO);
        return;
    }
    ((void (*)(id, SEL, BOOL))LIOriginalIgnoresScreenClip)(layer, command, ignores);
}

static void LISetMarginWidth(CALayer *layer, SEL command, double width) {
    LIIslandBinding *binding = LIAssociatedBinding(layer, &LILayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer) {
        if (NSThread.isMainThread && fabs(width) > 0.0001) binding.originalConfiguration[@"marginWidth"] = @(width);
        ((void (*)(id, SEL, double))LIOriginalMarginWidth)(layer, command, 0.0);
        return;
    }
    ((void (*)(id, SEL, double))LIOriginalMarginWidth)(layer, command, width);
}

static void LISetZoom(CALayer *layer, SEL command, double zoom) {
    LIIslandBinding *binding = LIAssociatedBinding(layer, &LILayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer) {
        if (NSThread.isMainThread && fabs(zoom) > 0.0001) binding.originalConfiguration[@"zoom"] = @(zoom);
        ((void (*)(id, SEL, double))LIOriginalZoom)(layer, command, 0.0);
        return;
    }
    ((void (*)(id, SEL, double))LIOriginalZoom)(layer, command, zoom);
}

static void LISetAllowsInPlace(CALayer *layer, SEL command, BOOL allows) {
    LIIslandBinding *binding = LIAssociatedBinding(layer, &LILayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer) {
        if (NSThread.isMainThread && allows) binding.originalConfiguration[@"allowsInPlaceFiltering"] = @(allows);
        ((void (*)(id, SEL, BOOL))LIOriginalAllowsInPlace)(layer, command, NO);
        return;
    }
    ((void (*)(id, SEL, BOOL))LIOriginalAllowsInPlace)(layer, command, allows);
}

static void LISetGroupName(CALayer *layer, SEL command, NSString *groupName) {
    LIIslandBinding *binding = LIAssociatedBinding(layer, &LILayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer && binding.groupName) {
        if (NSThread.isMainThread && (!groupName || ![groupName isEqualToString:binding.groupName])) {
            binding.originalConfiguration[@"groupName"] = groupName ? [groupName copy] : NSNull.null;
        }
        ((void (*)(id, SEL, id))LIOriginalGroupName)(layer, command, binding.groupName);
        return;
    }
    ((void (*)(id, SEL, id))LIOriginalGroupName)(layer, command, groupName);
}

static void LISetGroupNamespace(CALayer *layer, SEL command, NSString *ns) {
    LIIslandBinding *binding = LIAssociatedBinding(layer, &LILayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer) {
        NSString *expected = @"com.ning.liquidislandmusic.glass";
        if (NSThread.isMainThread && (!ns || ![ns isEqualToString:expected])) {
            binding.originalConfiguration[@"groupNamespace"] = ns ? [ns copy] : NSNull.null;
        }
        ((void (*)(id, SEL, id))LIOriginalGroupNamespace)(layer, command, expected);
        return;
    }
    ((void (*)(id, SEL, id))LIOriginalGroupNamespace)(layer, command, ns);
}

static void LISetUsesGlobalGroupNamespace(CALayer *layer, SEL command, BOOL usesGlobal) {
    LIIslandBinding *binding = LIAssociatedBinding(layer, &LILayerBindingKey);
    if (binding.active && !binding.applying && binding.backdrop == layer) {
        if (NSThread.isMainThread && usesGlobal) {
            binding.originalConfiguration[@"usesGlobalGroupNamespace"] = @(usesGlobal);
        }
        ((void (*)(id, SEL, BOOL))LIOriginalUsesGlobalGroupNamespace)(layer, command, NO);
        return;
    }
    ((void (*)(id, SEL, BOOL))LIOriginalUsesGlobalGroupNamespace)(layer, command, usesGlobal);
}

static void LIInstallOwnedSetter(Class cls, NSString *selectorName, IMP replacement, IMP *originalOut) {
    if (!cls || *originalOut) return;
    SEL selector = NSSelectorFromString(selectorName);
    Method method = class_getInstanceMethod(cls, selector);
    if (!LISignature(method, 3)) return;
    class_addMethod(cls, selector, method_getImplementation(method), method_getTypeEncoding(method));
    unsigned count = 0;
    Method *owned = class_copyMethodList(cls, &count);
    Method local = NULL;
    for (unsigned j = 0; j < count; ++j) {
        if (method_getName(owned[j]) == selector) local = owned[j];
    }
    free(owned);
    if (!local) return;
    *originalOut = method_setImplementation(local, replacement);
}

static void LIInstallLayerHook(void) {
    static BOOL installed = NO;
    if (installed) return;
    Class cls = LIBackdropLayerClass();
    if (!cls || cls == CALayer.class) return;
    LIInstallOwnedSetter(cls, @"setFilters:", (IMP)LISetFilters, &LIOriginalFilters);
    LIInstallOwnedSetter(cls, @"setEnabled:", (IMP)LISetEnabled, &LIOriginalEnabled);
    LIInstallOwnedSetter(cls, @"setScale:", (IMP)LISetScale, &LIOriginalScale);
    LIInstallOwnedSetter(cls, @"setIgnoresScreenClip:", (IMP)LISetIgnoresScreenClip, &LIOriginalIgnoresScreenClip);
    LIInstallOwnedSetter(cls, @"setMarginWidth:", (IMP)LISetMarginWidth, &LIOriginalMarginWidth);
    LIInstallOwnedSetter(cls, @"setZoom:", (IMP)LISetZoom, &LIOriginalZoom);
    LIInstallOwnedSetter(cls, @"setAllowsInPlaceFiltering:", (IMP)LISetAllowsInPlace, &LIOriginalAllowsInPlace);
    LIInstallOwnedSetter(cls, @"setGroupName:", (IMP)LISetGroupName, &LIOriginalGroupName);
    LIInstallOwnedSetter(cls, @"setGroupNamespace:", (IMP)LISetGroupNamespace, &LIOriginalGroupNamespace);
    LIInstallOwnedSetter(cls, @"setUsesGlobalGroupNamespace:", (IMP)LISetUsesGlobalGroupNamespace, &LIOriginalUsesGlobalGroupNamespace);
    if (LIOriginalFilters) installed = YES;
}

// Per-class alpha lock for _blobEnablingBlackFillView / _gainMapView so SpringBoard
// transitions cannot briefly flash the opaque black fill back to alpha = 1 while expanded.
static NSMutableDictionary<NSString *, NSValue *> *LIOriginalAlphaImps(void) {
    static NSMutableDictionary<NSString *, NSValue *> *map;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ map = [NSMutableDictionary dictionary]; });
    return map;
}

static void LIHookedSetAlpha(UIView *selfView, SEL _cmd, CGFloat alpha) {
    NSNumber *updating = objc_getAssociatedObject(selfView, &LIUpdatingAlphaKey);
    NSNumber *suppressed = objc_getAssociatedObject(selfView, &LISuppressedAlphaKey);
    CGFloat effectiveAlpha = alpha;
    if (suppressed.boolValue && !updating.boolValue) {
        // Record latest requested non-zero alpha for clean restoration on collapse.
        if (objc_getAssociatedObject(selfView, &LIBlackFillOriginalAlphaKey)) {
            objc_setAssociatedObject(selfView, &LIBlackFillOriginalAlphaKey, @(alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (objc_getAssociatedObject(selfView, &LIGainMapOriginalAlphaKey)) {
            objc_setAssociatedObject(selfView, &LIGainMapOriginalAlphaKey, @(alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (objc_getAssociatedObject(selfView, &LIChromeOriginalAlphaKey)) {
            objc_setAssociatedObject(selfView, &LIChromeOriginalAlphaKey, @(alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        effectiveAlpha = 0.0;
    }
    Class cls = object_getClass(selfView);
    IMP orig = NULL;
    NSMutableDictionary<NSString *, NSValue *> *map = LIOriginalAlphaImps();
    while (cls) {
        NSValue *val = map[NSStringFromClass(cls)];
        if (val) { orig = (IMP)val.pointerValue; break; }
        cls = class_getSuperclass(cls);
    }
    if (orig) {
        ((void (*)(id, SEL, CGFloat))orig)(selfView, _cmd, effectiveAlpha);
    }
}

static void LIInstallAlphaLockForClass(Class cls) {
    if (!cls || cls == UIView.class || ![cls isSubclassOfClass:UIView.class]) return;
    NSString *key = NSStringFromClass(cls);
    if (!key) return;
    NSMutableDictionary<NSString *, NSValue *> *map = LIOriginalAlphaImps();
    if (map[key]) return;
    SEL sel = @selector(setAlpha:);
    Method method = class_getInstanceMethod(cls, sel);
    if (!LISignature(method, 3)) return;
    class_addMethod(cls, sel, method_getImplementation(method), method_getTypeEncoding(method));
    unsigned count = 0;
    Method *owned = class_copyMethodList(cls, &count);
    Method local = NULL;
    for (unsigned j = 0; j < count; ++j) {
        if (method_getName(owned[j]) == sel) local = owned[j];
    }
    free(owned);
    if (!local) return;
    IMP orig = method_setImplementation(local, (IMP)LIHookedSetAlpha);
    if (orig) map[key] = [NSValue valueWithPointer:(void *)orig];
}

@interface LIIslandViewLock : NSObject
@property(nonatomic, assign) UIView *target;
@property(nonatomic) BOOL locked;
@property(nonatomic) BOOL applying;
- (instancetype)initWithTarget:(UIView *)view;
- (void)detach;
@end

@implementation LIIslandViewLock
- (instancetype)initWithTarget:(UIView *)view {
    self = [super init];
    if (self && view) {
        _target = view;
        _locked = YES;
        @try {
            [view addObserver:self forKeyPath:@"alpha" options:NSKeyValueObservingOptionNew context:NULL];
            [view addObserver:self forKeyPath:@"hidden" options:NSKeyValueObservingOptionNew context:NULL];
        } @catch (__unused NSException *e) {}
    }
    return self;
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object
                        change:(NSDictionary<NSKeyValueChangeKey, id> *)change context:(void *)context {
    (void)change; (void)context;
    if (!_locked || _applying || object != _target) return;
    UIView *v = _target;
    if (!v) return;
    NSNumber *updating = objc_getAssociatedObject(v, &LIUpdatingAlphaKey);
    if (updating.boolValue) return;
    if ([keyPath isEqualToString:@"alpha"] && v.alpha > 0.001) {
        _applying = YES;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [v.layer removeAnimationForKey:@"opacity"];
        objc_setAssociatedObject(v, &LIUpdatingAlphaKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        v.alpha = 0.0;
        objc_setAssociatedObject(v, &LIUpdatingAlphaKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [CATransaction commit];
        _applying = NO;
    } else if ([keyPath isEqualToString:@"hidden"] && !v.hidden) {
        _applying = YES;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [v.layer removeAnimationForKey:@"hidden"];
        v.hidden = YES;
        [CATransaction commit];
        _applying = NO;
    }
}

- (void)detach {
    _locked = NO;
    UIView *v = _target;
    _target = nil;
    if (v) {
        @try { [v removeObserver:self forKeyPath:@"alpha"]; } @catch (__unused NSException *e) {}
        @try { [v removeObserver:self forKeyPath:@"hidden"]; } @catch (__unused NSException *e) {}
    }
}

- (void)dealloc {
    [self detach];
}
@end

static void LISetBackgroundTransparent(UIView *view, const void *origKey, BOOL transparent) {
    if (!view || ![view isKindOfClass:UIView.class]) return;
    LIInstallAlphaLockForClass(object_getClass(view));
    NSNumber *original = objc_getAssociatedObject(view, origKey);
    if (transparent) {
        if (!original) {
            original = @(view.alpha);
            objc_setAssociatedObject(view, origKey, original, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (!objc_getAssociatedObject(view, &LIOriginalHiddenKey)) {
            objc_setAssociatedObject(view, &LIOriginalHiddenKey, @(view.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        objc_setAssociatedObject(view, &LISuppressedAlphaKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        LIIslandViewLock *lock = objc_getAssociatedObject(view, &LIViewLockKey);
        if (!lock) {
            lock = [[LIIslandViewLock alloc] initWithTarget:view];
            objc_setAssociatedObject(view, &LIViewLockKey, lock, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [view.layer removeAnimationForKey:@"opacity"];
        [view.layer removeAnimationForKey:@"hidden"];
        objc_setAssociatedObject(view, &LIUpdatingAlphaKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (view.alpha != 0.0) view.alpha = 0.0;
        if (!view.hidden) view.hidden = YES;
        objc_setAssociatedObject(view, &LIUpdatingAlphaKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [CATransaction commit];
    } else if (original) {
        LIIslandViewLock *lock = objc_getAssociatedObject(view, &LIViewLockKey);
        if (lock) {
            [lock detach];
            objc_setAssociatedObject(view, &LIViewLockKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        objc_setAssociatedObject(view, &LISuppressedAlphaKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NSNumber *origHidden = objc_getAssociatedObject(view, &LIOriginalHiddenKey);
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        objc_setAssociatedObject(view, &LIUpdatingAlphaKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        view.alpha = original.doubleValue;
        if (origHidden) view.hidden = origHidden.boolValue;
        objc_setAssociatedObject(view, &LIUpdatingAlphaKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [CATransaction commit];
        objc_setAssociatedObject(view, origKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(view, &LIOriginalHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static BOOL LIIsNearBlackColor(UIColor *color) {
    if (!color) return NO;
    CGFloat r = 0.0, g = 0.0, b = 0.0, a = 0.0;
    if ([color getRed:&r green:&g blue:&b alpha:&a]) {
        return a > 0.5 && r < 0.08 && g < 0.08 && b < 0.08;
    }
    CGFloat w = 0.0;
    if ([color getWhite:&w alpha:&a]) {
        return a > 0.5 && w < 0.08;
    }
    return NO;
}

static BOOL LIIsNearBlackCGColor(CGColorRef cg) {
    if (!cg) return NO;
    return LIIsNearBlackColor([UIColor colorWithCGColor:cg]);
}

static void LISuppressLayerBorder(CALayer *layer, LIIslandBinding *binding) {
    if (!layer || !binding) return;
    if (layer.borderWidth > 0.01) {
        if (!objc_getAssociatedObject(layer, &LIBorderOriginalWidthKey)) {
            objc_setAssociatedObject(layer, &LIBorderOriginalWidthKey, @(layer.borderWidth), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [binding.suppressedBorderLayers addObject:layer];
        layer.borderWidth = 0.0;
    }
}

static void LISuppressChromeView(UIView *view, LIIslandBinding *binding) {
    if (!view || !binding || view == binding.backdropView) return;
    LISetBackgroundTransparent(view, &LIChromeOriginalAlphaKey, YES);
    [binding.suppressedChromeViews addObject:view];
    LISuppressLayerBorder(view.layer, binding);
}

static void LISuppressChromeViews(UIView *container, UIView *fill, UIView *gainMap, LIIslandBinding *binding) {
    if (!container || !binding) return;
    LISuppressLayerBorder(container.layer, binding);

    // 17.2 SBSystemApertureContainerView real ivars: _darkBkgKeyLineView, _lightBkgKeyLineView, _shadowView.
    Ivar chromeIvars[3] = {LIDarkKeyLineIvar, LILightKeyLineIvar, LIShadowViewIvar};
    for (unsigned i = 0; i < 3; ++i) {
        if (!chromeIvars[i]) continue;
        id iv = object_getIvar(container, chromeIvars[i]);
        if ([iv isKindOfClass:UIView.class] && iv != binding.backdropView) {
            LISuppressChromeView((UIView *)iv, binding);
        }
    }

    CGRect cBounds = container.bounds;
    // Also inspect direct subviews and grouping wrappers (_backgroundGroupingView / _subBackgroundGroupingView).
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithArray:container.subviews];
    NSUInteger idx = 0;
    while (idx < queue.count && idx < 48) {
        UIView *sub = queue[idx++];
        if (!sub || sub == binding.backdropView || sub == fill || sub == gainMap) continue;
        NSString *clsName = NSStringFromClass(object_getClass(sub)) ?: @"";
        BOOL looksLikeKeyLine =
            [clsName rangeOfString:@"KeyLine" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [clsName rangeOfString:@"Border" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [clsName rangeOfString:@"Stroke" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [clsName rangeOfString:@"Outline" options:NSCaseInsensitiveSearch].location != NSNotFound;
        if (looksLikeKeyLine) {
            LISuppressChromeView(sub, binding);
            continue;
        }
        BOOL sameSize = fabs(CGRectGetWidth(sub.frame) - CGRectGetWidth(cBounds)) < 16.0 &&
                        fabs(CGRectGetHeight(sub.frame) - CGRectGetHeight(cBounds)) < 16.0;
        if (sameSize) {
            LISuppressLayerBorder(sub.layer, binding);
            for (CALayer *subLayer in sub.layer.sublayers) {
                if (fabs(CGRectGetWidth(subLayer.frame) - CGRectGetWidth(cBounds)) < 16.0 &&
                    fabs(CGRectGetHeight(subLayer.frame) - CGRectGetHeight(cBounds)) < 16.0) {
                    LISuppressLayerBorder(subLayer, binding);
                }
            }
            // Descend into full-size grouping wrappers to catch nested keyline views.
            if ([clsName isEqualToString:@"UIView"] && sub.subviews.count > 0 && sub.subviews.count <= 12) {
                [queue addObjectsFromArray:sub.subviews];
            }
        }
    }
    for (CALayer *subLayer in container.layer.sublayers) {
        if (subLayer == binding.backdrop) continue;
        if (fabs(CGRectGetWidth(subLayer.frame) - CGRectGetWidth(cBounds)) < 16.0 &&
            fabs(CGRectGetHeight(subLayer.frame) - CGRectGetHeight(cBounds)) < 16.0) {
            LISuppressLayerBorder(subLayer, binding);
        }
    }
}

static void LIClearBlackPatchLayer(CALayer *layer, LIIslandBinding *binding, BOOL hideIfNearBlack) {
    if (!layer || !binding || layer == binding.backdrop) return;
    BOOL changed = NO;
    if (LIIsNearBlackCGColor(layer.backgroundColor)) {
        if (!objc_getAssociatedObject(layer, &LIPatchOriginalLayerBgKey)) {
            objc_setAssociatedObject(layer, &LIPatchOriginalLayerBgKey,
                                     [UIColor colorWithCGColor:layer.backgroundColor],
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        layer.backgroundColor = UIColor.clearColor.CGColor;
        changed = YES;
        if (hideIfNearBlack && layer.opacity > 0.01f) {
            if (!objc_getAssociatedObject(layer, &LIPatchOriginalLayerOpacityKey)) {
                objc_setAssociatedObject(layer, &LIPatchOriginalLayerOpacityKey, @(layer.opacity), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            layer.opacity = 0.0f;
        }
    } else if (hideIfNearBlack && layer.opacity > 0.01f) {
        if (!objc_getAssociatedObject(layer, &LIPatchOriginalLayerOpacityKey)) {
            objc_setAssociatedObject(layer, &LIPatchOriginalLayerOpacityKey, @(layer.opacity), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        layer.opacity = 0.0f;
        changed = YES;
    }
    if (changed) {
        [binding.clearedPatchLayers addObject:layer];
    }
}

static void LIClearWaveformLayers(UIView *waveformView, LIIslandBinding *binding) {
    if (!waveformView || !binding) return;
    // 17.2 MRUWaveformView uses pure CALayers: artworkDimLayer / fallbackLayer create the dark square behind bars.
    id dimLayer = LISendObject(waveformView, NSSelectorFromString(@"artworkDimLayer"));
    if ([dimLayer isKindOfClass:CALayer.class]) {
        LIClearBlackPatchLayer((CALayer *)dimLayer, binding, YES);
    }
    id fallbackLayer = LISendObject(waveformView, NSSelectorFromString(@"fallbackLayer"));
    if ([fallbackLayer isKindOfClass:CALayer.class]) {
        CALayer *fb = (CALayer *)fallbackLayer;
        if (!fb.mask) {
            LIClearBlackPatchLayer(fb, binding, NO);
        }
    }
    // Walk sublayers of the waveform view to clear any unmasked near-black backing layer while preserving thin bar layers.
    NSMutableArray<CALayer *> *stack = [NSMutableArray array];
    if (waveformView.layer.sublayers.count > 0) {
        [stack addObjectsFromArray:waveformView.layer.sublayers];
    }
    NSUInteger budget = 48;
    while (stack.count > 0 && budget > 0) {
        CALayer *layer = stack.lastObject;
        [stack removeLastObject];
        --budget;
        if (!layer || layer == binding.backdrop) continue;
        CGFloat w = CGRectGetWidth(layer.bounds);
        CGFloat h = CGRectGetHeight(layer.bounds);
        if (w >= 12.0 && h >= 12.0 && !layer.mask) {
            LIClearBlackPatchLayer(layer, binding, NO);
        }
        if (layer.sublayers.count > 0 && layer.sublayers.count <= 24) {
            [stack addObjectsFromArray:layer.sublayers];
        }
    }
}

static void LIClearBlackPatchView(UIView *view, LIIslandBinding *binding) {
    if (!view || !binding) return;
    BOOL changed = NO;
    if (LIIsNearBlackColor(view.backgroundColor)) {
        if (!objc_getAssociatedObject(view, &LIPatchOriginalBgColorKey)) {
            objc_setAssociatedObject(view, &LIPatchOriginalBgColorKey, view.backgroundColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        view.backgroundColor = UIColor.clearColor;
        changed = YES;
    }
    if (LIIsNearBlackCGColor(view.layer.backgroundColor)) {
        if (!objc_getAssociatedObject(view, &LIPatchOriginalLayerBgKey)) {
            objc_setAssociatedObject(view, &LIPatchOriginalLayerBgKey,
                                     [UIColor colorWithCGColor:view.layer.backgroundColor],
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        view.layer.backgroundColor = UIColor.clearColor.CGColor;
        changed = YES;
    }
    if (changed) {
        if (!objc_getAssociatedObject(view, &LIPatchOriginalOpaqueKey)) {
            objc_setAssociatedObject(view, &LIPatchOriginalOpaqueKey, @(view.opaque), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        view.opaque = NO;
        [binding.clearedPatchViews addObject:view];
    }
}

static void LIClearNowPlayingBlackPatchesWalk(UIView *view, UIView *backdropView, UIView *fill, UIView *gainMap,
                                              LIIslandBinding *binding, BOOL inWaveform, NSUInteger depth, NSUInteger *budget) {
    if (!view || !*budget || depth > 14) return;
    if (view == backdropView || view == fill || view == gainMap) return;
    --*budget;

    NSString *clsName = NSStringFromClass(object_getClass(view)) ?: @"";
    BOOL isWaveformClass =
        [clsName rangeOfString:@"Waveform" options:NSCaseInsensitiveSearch].location != NSNotFound ||
        [clsName rangeOfString:@"Equalizer" options:NSCaseInsensitiveSearch].location != NSNotFound ||
        [clsName rangeOfString:@"Visualizer" options:NSCaseInsensitiveSearch].location != NSNotFound ||
        [clsName rangeOfString:@"PackageView" options:NSCaseInsensitiveSearch].location != NSNotFound ||
        [clsName rangeOfString:@"CAPackage" options:NSCaseInsensitiveSearch].location != NSNotFound;
    BOOL isWaveformNode = inWaveform || isWaveformClass;

    if (isWaveformClass) {
        LIClearWaveformLayers(view, binding);
    }

    // Never touch album artwork UIImageView or text labels.
    BOOL isImageWithContent = [view isKindOfClass:UIImageView.class] && ((UIImageView *)view).image != nil;
    BOOL isLabel = [view isKindOfClass:UILabel.class];
    if (!isImageWithContent && !isLabel) {
        CGFloat w = CGRectGetWidth(view.bounds);
        CGFloat h = CGRectGetHeight(view.bounds);
        BOOL isTinyBar = (w < 6.0 || h < 6.0);
        if (!isTinyBar && (isWaveformNode || (w >= 14.0 && h >= 14.0 && w <= 90.0 && h <= 90.0))) {
            LIClearBlackPatchView(view, binding);
        }
    }

    for (UIView *child in view.subviews) {
        LIClearNowPlayingBlackPatchesWalk(child, backdropView, fill, gainMap, binding, isWaveformNode, depth + 1, budget);
    }
}

static void LIClearNowPlayingBlackPatches(UIView *container, UIView *fill, UIView *gainMap, LIIslandBinding *binding) {
    if (!container || !binding) return;
    NSUInteger budget = 256;
    for (UIView *sub in container.subviews) {
        LIClearNowPlayingBlackPatchesWalk(sub, binding.backdropView, fill, gainMap, binding, NO, 0, &budget);
    }
}

static void LIRestoreChromeAndPatches(LIIslandBinding *binding) {
    if (!binding) return;
    for (UIView *v in [binding.suppressedChromeViews allObjects]) {
        LISetBackgroundTransparent(v, &LIChromeOriginalAlphaKey, NO);
    }
    [binding.suppressedChromeViews removeAllObjects];

    for (CALayer *layer in [binding.suppressedBorderLayers allObjects]) {
        NSNumber *origW = objc_getAssociatedObject(layer, &LIBorderOriginalWidthKey);
        if (origW) {
            layer.borderWidth = origW.doubleValue;
            objc_setAssociatedObject(layer, &LIBorderOriginalWidthKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    [binding.suppressedBorderLayers removeAllObjects];

    for (UIView *v in [binding.clearedPatchViews allObjects]) {
        UIColor *origBg = objc_getAssociatedObject(v, &LIPatchOriginalBgColorKey);
        if (origBg) {
            v.backgroundColor = origBg;
            objc_setAssociatedObject(v, &LIPatchOriginalBgColorKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        UIColor *origLayerBg = objc_getAssociatedObject(v, &LIPatchOriginalLayerBgKey);
        if (origLayerBg) {
            v.layer.backgroundColor = origLayerBg.CGColor;
            objc_setAssociatedObject(v, &LIPatchOriginalLayerBgKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        NSNumber *origOpaque = objc_getAssociatedObject(v, &LIPatchOriginalOpaqueKey);
        if (origOpaque) {
            v.opaque = origOpaque.boolValue;
            objc_setAssociatedObject(v, &LIPatchOriginalOpaqueKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    [binding.clearedPatchViews removeAllObjects];

    for (CALayer *layer in [binding.clearedPatchLayers allObjects]) {
        UIColor *origLayerBg = objc_getAssociatedObject(layer, &LIPatchOriginalLayerBgKey);
        if (origLayerBg) {
            layer.backgroundColor = origLayerBg.CGColor;
            objc_setAssociatedObject(layer, &LIPatchOriginalLayerBgKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        NSNumber *origOpacity = objc_getAssociatedObject(layer, &LIPatchOriginalLayerOpacityKey);
        if (origOpacity) {
            layer.opacity = origOpacity.floatValue;
            objc_setAssociatedObject(layer, &LIPatchOriginalLayerOpacityKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    [binding.clearedPatchLayers removeAllObjects];
}

static uint64_t LIReadyState(void) {
    static int token = -1;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        int t = -1;
        if (notify_register_check(LI_ISLAND_BACKBOARD_READY_STATE, &t) == NOTIFY_STATUS_OK) token = t;
    });
    if (token < 0) return LI_ISLAND_READY_OFF;
    uint64_t state = LI_ISLAND_READY_OFF;
    if (notify_get_state(token, &state) != NOTIFY_STATUS_OK) return LI_ISLAND_READY_OFF;
    return state;
}

static NSHashTable<UIView *> *LISeen(void) {
    static NSHashTable<UIView *> *seen;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ seen = [NSHashTable weakObjectsHashTable]; });
    return seen;
}

static void LIRestoreBinding(LIIslandBinding *binding) {
    if (!binding) return;
    LIRestoreChromeAndPatches(binding);
    CALayer *layer = binding.backdrop;
    if (layer && LIAssociatedBinding(layer, &LILayerBindingKey) == binding) {
        LISetWeakBinding(layer, &LILayerBindingKey, nil);
    }
    if (binding.active && layer) {
        binding.applying = YES;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        @try {
            layer.filters = binding.originalFilters;
            LIRestoreConfiguration(layer, binding.originalConfiguration);
        } @catch (__unused NSException *exception) {}
        @finally {
            [CATransaction commit];
            binding.applying = NO;
        }
    }
    binding.active = NO;
    binding.cachedFilter = nil;
    binding.filterName = nil;
    binding.packed = 0;
    if (binding.backdropView) {
        binding.backdropView.hidden = YES;
        [binding.backdropView removeFromSuperview];
        binding.backdropView = nil;
    }
    binding.backdrop = nil;
}

static void LIRefreshContainer(UIView *container) {
    if (!container || !LIBlackFillIvar || !LIGainMapIvar) return;
    if (![NSThread isMainThread]) {
        __weak UIView *weakContainer = container;
        dispatch_async(dispatch_get_main_queue(), ^{
            UIView *live = weakContainer;
            if (live) LIRefreshContainer(live);
        });
        return;
    }
    [LISeen() addObject:container];

    UIView *fill = (UIView *)object_getIvar(container, LIBlackFillIvar);
    UIView *gainMap = (UIView *)object_getIvar(container, LIGainMapIvar);
    if (!fill || !gainMap) return;

    uint64_t ready = LIReadyState();
    BOOL expanded = (ready != LI_ISLAND_READY_OFF) && LIIsExpandedNowPlaying(container);

    LIIslandBinding *binding = objc_getAssociatedObject(container, &LIBindingKey);
    if (!expanded) {
        LISetBackgroundTransparent(gainMap, &LIGainMapOriginalAlphaKey, NO);
        LISetBackgroundTransparent(fill, &LIBlackFillOriginalAlphaKey, NO);
        if (binding) {
            LIRestoreBinding(binding);
            objc_setAssociatedObject(container, &LIBindingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }

    if (!binding) {
        int slot = LIIslandAcquireSlot(LIUsedSlots, LI_ISLAND_MAX_SLOTS);
        if (slot < 0) return;
        binding = [LIIslandBinding new];
        binding.slot = (uint32_t)slot;
        binding.container = container;
        binding.groupName = [NSString stringWithFormat:@"com.ning.liquidislandmusic.slot.%u", binding.slot];
        char stateName[128];
        snprintf(stateName, sizeof(stateName), LI_ISLAND_STATE_SLOT_PREFIX "%u", binding.slot);
        int token = -1;
        if (notify_register_check(stateName, &token) == NOTIFY_STATUS_OK) binding.token = token;
        objc_setAssociatedObject(container, &LIBindingKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    if (!binding.backdropView) {
        LIIslandBackdropView *bv = [[LIIslandBackdropView alloc] initWithFrame:container.bounds];
        bv.userInteractionEnabled = NO;
        bv.backgroundColor = UIColor.clearColor;
        bv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        bv.layer.cornerCurve = kCACornerCurveContinuous;
        bv.layer.masksToBounds = YES;
        binding.backdropView = bv;
        binding.backdrop = bv.layer;
        binding.originalFilters = bv.layer.filters;
        binding.originalConfiguration = LICopyConfiguration(bv.layer);
        binding.needsConfigSync = YES;
        LISetWeakBinding(bv.layer, &LILayerBindingKey, binding);
    }

    LIIslandBackdropView *bv = binding.backdropView;
    if (bv.superview != container) {
        [container insertSubview:bv atIndex:0];
    } else if (container.subviews.firstObject != bv) {
        [container sendSubviewToBack:bv];
    }

    CGRect bounds = container.bounds;
    CGFloat radius = LIResolveCornerRadius(container, fill, gainMap);
    if (bv.hidden) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        bv.frame = bounds;
        bv.layer.cornerRadius = radius;
        bv.hidden = NO;
        [CATransaction commit];
    } else {
        if (!CGRectEqualToRect(bv.frame, bounds)) bv.frame = bounds;
        if (fabs(bv.layer.cornerRadius - radius) > 0.1) bv.layer.cornerRadius = radius;
    }

    CGFloat scale = container.window.screen.scale;
    if (!isfinite(scale) || scale < 1.0) scale = UIScreen.mainScreen.scale;
    // Dynamic Island Now Playing content is always light-on-dark; keep dark glass optics
    // so album artwork, titles, waveform and controls stay crisp over any wallpaper/app.
    uint64_t packed = LIIslandPackGeometryState((float)CGRectGetWidth(bounds),
                                                (float)CGRectGetHeight(bounds),
                                                (float)radius,
                                                (float)scale,
                                                true,
                                                false);
    if (packed == 0ULL) return;

    BOOL geometryChanged = (packed != binding.packed);
    if (geometryChanged && binding.token >= 0) {
        notify_set_state(binding.token, packed);
        char stateName[128];
        snprintf(stateName, sizeof(stateName), LI_ISLAND_STATE_SLOT_PREFIX "%u", binding.slot);
        notify_post(stateName);
        binding.packed = packed;
        binding.variant ^= 1U;
    }

    BOOL probe = (ready == LI_ISLAND_READY_PROBE_FALLBACK);
    NSString *filterName = [NSString stringWithFormat:@"%s%u.dark.v%u",
                            LI_ISLAND_FILTER_PREFIX, binding.slot, (unsigned)binding.variant];
    if (LIApply(binding, filterName, probe)) {
        LISetBackgroundTransparent(gainMap, &LIGainMapOriginalAlphaKey, YES);
        LISetBackgroundTransparent(fill, &LIBlackFillOriginalAlphaKey, YES);
        LISuppressChromeViews(container, fill, gainMap, binding);
        LIClearNowPlayingBlackPatches(container, fill, gainMap, binding);
    }
}

static void LITickAll(void) {
    for (UIView *view in [LISeen() allObjects]) {
        LIRefreshContainer(view);
    }
}

static IMP LIOriginalContainerLayout = NULL;
static IMP LIOriginalContainerWindow = NULL;
static IMP LIOriginalContainerTraits = NULL;
static IMP LIOriginalContainerBounds = NULL;
static IMP LIOriginalContainerFrame = NULL;
static Class LIContainerClass = Nil;

static void LIContainerLayoutHook(UIView *selfView, SEL _cmd) {
    if (LIOriginalContainerLayout) ((void (*)(id, SEL))LIOriginalContainerLayout)(selfView, _cmd);
    LIRefreshContainer(selfView);
}

static void LIContainerWindowHook(UIView *selfView, SEL _cmd) {
    if (LIOriginalContainerWindow) ((void (*)(id, SEL))LIOriginalContainerWindow)(selfView, _cmd);
    LIRefreshContainer(selfView);
}

static void LIContainerTraitsHook(UIView *selfView, SEL _cmd, UITraitCollection *previous) {
    if (LIOriginalContainerTraits) ((void (*)(id, SEL, id))LIOriginalContainerTraits)(selfView, _cmd, previous);
    LIIslandBinding *binding = objc_getAssociatedObject(selfView, &LIBindingKey);
    if (binding) binding.needsConfigSync = YES;
    LIRefreshContainer(selfView);
}

static void LIContainerBoundsHook(UIView *selfView, SEL _cmd, CGRect bounds) {
    if (LIOriginalContainerBounds) ((void (*)(id, SEL, CGRect))LIOriginalContainerBounds)(selfView, _cmd, bounds);
    LIRefreshContainer(selfView);
}

static void LIContainerFrameHook(UIView *selfView, SEL _cmd, CGRect frame) {
    if (LIOriginalContainerFrame) ((void (*)(id, SEL, CGRect))LIOriginalContainerFrame)(selfView, _cmd, frame);
    LIRefreshContainer(selfView);
}

static void LIInstallContainerHooks(void) {
    static BOOL installed = NO;
    if (installed) return;
    Class cls = NSClassFromString(@"SBSystemApertureContainerView");
    if (!cls || cls == UIView.class || ![cls isSubclassOfClass:UIView.class]) return;
    if (!class_getInstanceMethod(cls, @selector(layoutSubviews)) ||
        !class_getInstanceMethod(cls, LIElementViewControllerSelector())) return;

    Ivar blackFill = class_getInstanceVariable(cls, "_blobEnablingBlackFillView");
    Ivar gainMap = class_getInstanceVariable(cls, "_gainMapView");
    if (!blackFill || !gainMap) return;
    const char *fillEnc = ivar_getTypeEncoding(blackFill);
    const char *gainEnc = ivar_getTypeEncoding(gainMap);
    if (!fillEnc || fillEnc[0] != '@' || !gainEnc || gainEnc[0] != '@') return;

    LIBlackFillIvar = blackFill;
    LIGainMapIvar = gainMap;
    Ivar darkKL = class_getInstanceVariable(cls, "_darkBkgKeyLineView");
    if (darkKL) {
        const char *enc = ivar_getTypeEncoding(darkKL);
        if (enc && enc[0] == '@') LIDarkKeyLineIvar = darkKL;
    }
    Ivar lightKL = class_getInstanceVariable(cls, "_lightBkgKeyLineView");
    if (lightKL) {
        const char *enc = ivar_getTypeEncoding(lightKL);
        if (enc && enc[0] == '@') LILightKeyLineIvar = lightKL;
    }
    Ivar shadowV = class_getInstanceVariable(cls, "_shadowView");
    if (shadowV) {
        const char *enc = ivar_getTypeEncoding(shadowV);
        if (enc && enc[0] == '@') LIShadowViewIvar = shadowV;
    }
    LIContainerClass = cls;

    SEL selectors[5] = {
        @selector(layoutSubviews),
        @selector(didMoveToWindow),
        @selector(traitCollectionDidChange:),
        @selector(setBounds:),
        @selector(setFrame:)
    };
    unsigned argCounts[5] = {2, 2, 3, 3, 3};
    IMP replacements[5] = {
        (IMP)LIContainerLayoutHook,
        (IMP)LIContainerWindowHook,
        (IMP)LIContainerTraitsHook,
        (IMP)LIContainerBoundsHook,
        (IMP)LIContainerFrameHook
    };
    IMP *originals[5] = {
        &LIOriginalContainerLayout,
        &LIOriginalContainerWindow,
        &LIOriginalContainerTraits,
        &LIOriginalContainerBounds,
        &LIOriginalContainerFrame
    };

    for (unsigned i = 0; i < 5; ++i) {
        Method m = class_getInstanceMethod(cls, selectors[i]);
        if (!LISignature(m, argCounts[i])) continue;
        class_addMethod(cls, selectors[i], method_getImplementation(m), method_getTypeEncoding(m));
        unsigned count = 0;
        Method *owned = class_copyMethodList(cls, &count);
        Method local = NULL;
        for (unsigned j = 0; j < count; ++j) {
            if (method_getName(owned[j]) == selectors[i]) local = owned[j];
        }
        free(owned);
        if (!local) continue;
        *originals[i] = method_setImplementation(local, replacements[i]);
    }
    if (LIOriginalContainerLayout) installed = YES;
}

static void LIScanView(UIView *view, NSUInteger *budget) {
    if (!view || !*budget) return;
    --*budget;
    if (LIContainerClass && [view isKindOfClass:LIContainerClass]) {
        LIRefreshContainer(view);
    }
    for (UIView *child in view.subviews) {
        LIScanView(child, budget);
    }
}

static void LIBackboardStateChanged(CFNotificationCenterRef center, void *observer, CFStringRef name,
                                    const void *object, CFDictionaryRef info) {
    (void)center; (void)observer; (void)name; (void)object; (void)info;
    dispatch_async(dispatch_get_main_queue(), ^{ LITickAll(); });
}

static NSString *LIDescribeCGColor(CGColorRef cg) {
    if (!cg) return @"nil";
    UIColor *c = [UIColor colorWithCGColor:cg];
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if ([c getRed:&r green:&g blue:&b alpha:&a]) {
        return [NSString stringWithFormat:@"rgba(%.2f,%.2f,%.2f,%.2f)", r, g, b, a];
    }
    CGFloat w = 0;
    if ([c getWhite:&w alpha:&a]) {
        return [NSString stringWithFormat:@"wa(%.2f,%.2f)", w, a];
    }
    return @"other";
}

static NSDictionary *LIDescribeLayerBrief(CALayer *layer, NSUInteger depth) {
    if (!layer || depth > 3) return @{};
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[@"cls"] = NSStringFromClass(object_getClass(layer)) ?: @"";
    d[@"bounds"] = NSStringFromCGRect(layer.bounds);
    d[@"bg"] = LIDescribeCGColor(layer.backgroundColor);
    d[@"opaque"] = @(layer.opaque);
    d[@"opacity"] = @(layer.opacity);
    d[@"hidden"] = @(layer.hidden);
    d[@"hasMask"] = @(layer.mask != nil);
    d[@"hasContents"] = @(layer.contents != nil);
    if (layer.compositingFilter) d[@"compFilter"] = [layer.compositingFilter description];
    if (layer.filters.count > 0) d[@"filterCount"] = @(layer.filters.count);
    if (depth < 3 && layer.sublayers.count > 0) {
        NSMutableArray *subs = [NSMutableArray array];
        NSUInteger lim = MIN((NSUInteger)12, layer.sublayers.count);
        for (NSUInteger i = 0; i < lim; ++i) {
            [subs addObject:LIDescribeLayerBrief(layer.sublayers[i], depth + 1)];
        }
        d[@"sublayers"] = subs;
    }
    return d;
}

static void LIWriteWaveformDiagOnce(UIView *waveformView) {
    static BOOL wrote = NO;
    if (wrote || !waveformView) return;
    if (CGRectGetWidth(waveformView.bounds) < 10.0) return;
    wrote = YES;
    @try {
        NSMutableDictionary *info = [NSMutableDictionary dictionary];
        info[@"bundle"] = NSBundle.mainBundle.bundleIdentifier ?: @"";
        info[@"viewCls"] = NSStringFromClass(object_getClass(waveformView)) ?: @"";
        info[@"bounds"] = NSStringFromCGRect(waveformView.bounds);
        info[@"bg"] = LIDescribeCGColor(waveformView.backgroundColor.CGColor);
        info[@"opaque"] = @(waveformView.opaque);
        if (waveformView.superview) {
            info[@"superCls"] = NSStringFromClass(object_getClass(waveformView.superview)) ?: @"";
            info[@"superBg"] = LIDescribeCGColor(waveformView.superview.backgroundColor.CGColor);
            info[@"superOpaque"] = @(waveformView.superview.opaque);
            info[@"superLayerBg"] = LIDescribeCGColor(waveformView.superview.layer.backgroundColor);
        }
        info[@"layer"] = LIDescribeLayerBrief(waveformView.layer, 0);
        NSArray<NSString *> *propNames = @[@"contentLayer", @"artworkLayer", @"artworkDimLayer", @"artworkLightenLayer", @"fallbackLayer"];
        NSMutableDictionary *props = [NSMutableDictionary dictionary];
        for (NSString *pn in propNames) {
            id obj = LISendObject(waveformView, NSSelectorFromString(pn));
            if ([obj isKindOfClass:CALayer.class]) {
                props[pn] = LIDescribeLayerBrief((CALayer *)obj, 2);
            }
        }
        info[@"props"] = props;
        NSData *json = [NSJSONSerialization dataWithJSONObject:info options:NSJSONWritingPrettyPrinted error:nil];
        if (json) {
            [json writeToFile:@"/var/mobile/Library/Accessibility/li-waveform-diag.json" atomically:YES];
        }
    } @catch (__unused NSException *e) {}
}

static void LIClearMediaRemoteLayer(CALayer *layer, BOOL forceHide) {
    if (!layer) return;
    if (layer.opaque) layer.opaque = NO;
    if (LIIsNearBlackCGColor(layer.backgroundColor)) {
        layer.backgroundColor = nil;
    }
    if (forceHide) {
        if (!layer.hidden) layer.hidden = YES;
        if (layer.opacity > 0.01f) layer.opacity = 0.0f;
    }
}

static void LICleanMediaRemoteWaveformView(UIView *waveformView) {
    if (!waveformView) return;
    LIWriteWaveformDiagOnce(waveformView);

    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    // 1. Clear waveform view itself and up to 2 compact parent wrappers (e.g. MRUActivityAccessoryView).
    UIView *cur = waveformView;
    for (int up = 0; up < 3 && cur; ++up) {
        CGFloat w = CGRectGetWidth(cur.bounds);
        CGFloat h = CGRectGetHeight(cur.bounds);
        if (up == 0 || (w > 10.0 && h > 10.0 && w <= 120.0 && h <= 120.0)) {
            if (cur.opaque) cur.opaque = NO;
            if (LIIsNearBlackColor(cur.backgroundColor)) cur.backgroundColor = UIColor.clearColor;
            LIClearMediaRemoteLayer(cur.layer, NO);
        }
        cur = cur.superview;
    }

    // 2. Clear barsContainerView / barsView opaque or near-black background.
    NSArray<NSString *> *subViewProps = @[@"barsContainerView", @"barsView"];
    for (NSString *pn in subViewProps) {
        id sv = LISendObject(waveformView, NSSelectorFromString(pn));
        if ([sv isKindOfClass:UIView.class]) {
            UIView *v = (UIView *)sv;
            if (v.opaque) v.opaque = NO;
            if (LIIsNearBlackColor(v.backgroundColor)) v.backgroundColor = UIColor.clearColor;
            LIClearMediaRemoteLayer(v.layer, NO);
        }
    }

    // 3. Clear MRUWaveformView pure CALayer properties (artworkDimLayer / fallbackLayer / contentLayer / artworkLayer).
    id dimLayer = LISendObject(waveformView, NSSelectorFromString(@"artworkDimLayer"));
    if ([dimLayer isKindOfClass:CALayer.class]) {
        LIClearMediaRemoteLayer((CALayer *)dimLayer, YES);
    }
    NSArray<NSString *> *layerProps = @[@"contentLayer", @"artworkLayer", @"artworkLightenLayer", @"fallbackLayer"];
    for (NSString *pn in layerProps) {
        id obj = LISendObject(waveformView, NSSelectorFromString(pn));
        if ([obj isKindOfClass:CALayer.class]) {
            CALayer *l = (CALayer *)obj;
            LIClearMediaRemoteLayer(l, NO);
        }
    }

    // 4. Walk unmasked sublayers >= 12x12 to strip any opaque/near-black square backing while preserving thin bars.
    NSMutableArray<CALayer *> *stack = [NSMutableArray array];
    if (waveformView.layer.sublayers.count > 0) [stack addObjectsFromArray:waveformView.layer.sublayers];
    NSUInteger budget = 64;
    while (stack.count > 0 && budget > 0) {
        CALayer *l = stack.lastObject;
        [stack removeLastObject];
        --budget;
        CGFloat w = CGRectGetWidth(l.bounds);
        CGFloat h = CGRectGetHeight(l.bounds);
        if (w >= 12.0 && h >= 12.0) {
            if (l.opaque) l.opaque = NO;
            if (!l.mask && LIIsNearBlackCGColor(l.backgroundColor)) {
                l.backgroundColor = nil;
            }
        }
        if (l.sublayers.count > 0 && l.sublayers.count <= 24) {
            [stack addObjectsFromArray:l.sublayers];
        }
    }

    [CATransaction commit];
}

static IMP LIOriginalWaveformLayout = NULL;
static IMP LIOriginalWaveformWindow = NULL;
static IMP LIOriginalWaveformUpdateLayers = NULL;
static IMP LIOriginalWaveformVisualStyle = NULL;
static IMP LIOriginalWaveformArtworkFilters = NULL;

static void LIWaveformLayoutHook(UIView *selfView, SEL _cmd) {
    if (LIOriginalWaveformLayout) ((void (*)(id, SEL))LIOriginalWaveformLayout)(selfView, _cmd);
    LICleanMediaRemoteWaveformView(selfView);
}

static void LIWaveformWindowHook(UIView *selfView, SEL _cmd) {
    if (LIOriginalWaveformWindow) ((void (*)(id, SEL))LIOriginalWaveformWindow)(selfView, _cmd);
    LICleanMediaRemoteWaveformView(selfView);
}

static void LIWaveformUpdateLayersHook(UIView *selfView, SEL _cmd) {
    if (LIOriginalWaveformUpdateLayers) ((void (*)(id, SEL))LIOriginalWaveformUpdateLayers)(selfView, _cmd);
    LICleanMediaRemoteWaveformView(selfView);
}

static void LIWaveformVisualStyleHook(UIView *selfView, SEL _cmd) {
    if (LIOriginalWaveformVisualStyle) ((void (*)(id, SEL))LIOriginalWaveformVisualStyle)(selfView, _cmd);
    LICleanMediaRemoteWaveformView(selfView);
}

static void LIWaveformArtworkFiltersHook(UIView *selfView, SEL _cmd) {
    if (LIOriginalWaveformArtworkFilters) ((void (*)(id, SEL))LIOriginalWaveformArtworkFilters)(selfView, _cmd);
    LICleanMediaRemoteWaveformView(selfView);
}

static void LIInstallMediaRemoteUIHooks(void) {
    static BOOL installed = NO;
    if (installed) return;
    Class cls = NSClassFromString(@"MRUWaveformView");
    if (!cls || cls == UIView.class || ![cls isSubclassOfClass:UIView.class]) return;

    SEL selectors[5] = {
        @selector(layoutSubviews),
        @selector(didMoveToWindow),
        NSSelectorFromString(@"updateLayers"),
        NSSelectorFromString(@"updateVisualStyle"),
        NSSelectorFromString(@"updateArtworkFilters")
    };
    IMP replacements[5] = {
        (IMP)LIWaveformLayoutHook,
        (IMP)LIWaveformWindowHook,
        (IMP)LIWaveformUpdateLayersHook,
        (IMP)LIWaveformVisualStyleHook,
        (IMP)LIWaveformArtworkFiltersHook
    };
    IMP *originals[5] = {
        &LIOriginalWaveformLayout,
        &LIOriginalWaveformWindow,
        &LIOriginalWaveformUpdateLayers,
        &LIOriginalWaveformVisualStyle,
        &LIOriginalWaveformArtworkFilters
    };

    for (unsigned i = 0; i < 5; ++i) {
        Method m = class_getInstanceMethod(cls, selectors[i]);
        if (!LISignature(m, 2)) continue;
        class_addMethod(cls, selectors[i], method_getImplementation(m), method_getTypeEncoding(m));
        unsigned count = 0;
        Method *owned = class_copyMethodList(cls, &count);
        Method local = NULL;
        for (unsigned j = 0; j < count; ++j) {
            if (method_getName(owned[j]) == selectors[i]) local = owned[j];
        }
        free(owned);
        if (!local) continue;
        *originals[i] = method_setImplementation(local, replacements[i]);
    }
    if (LIOriginalWaveformLayout || LIOriginalWaveformUpdateLayers) installed = YES;
}

__attribute__((constructor)) static void LIIslandMusicInitialize(void) {
    @autoreleasepool {
        NSBundle *bundle = NSBundle.mainBundle;
        NSString *bid = bundle.bundleIdentifier ?: @"";

        if ([bid isEqualToString:@"com.apple.MediaRemoteUI"] ||
            [bid isEqualToString:@"com.apple.MediaRemoteUIService"]) {
            static dispatch_once_t mruOnce;
            dispatch_once(&mruOnce, ^{
                if ([NSThread isMainThread]) LIInstallMediaRemoteUIHooks();
                dispatch_async(dispatch_get_main_queue(), ^{
                    LIInstallMediaRemoteUIHooks();
                });
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{
                    LIInstallMediaRemoteUIHooks();
                });
            });
            return;
        }

        if (![bid isEqualToString:@"com.apple.springboard"] ||
            ![bundle.executablePath.lastPathComponent isEqualToString:@"SpringBoard"]) return;

        static dispatch_once_t once;
        dispatch_once(&once, ^{
            if ([NSThread isMainThread]) {
                LIInstallLayerHook();
                LIInstallContainerHooks();
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                LIInstallLayerHook();
                LIInstallContainerHooks();

                CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
                CFNotificationCenterAddObserver(center, NULL, LIBackboardStateChanged,
                                                CFSTR(LI_ISLAND_BACKBOARD_READY_NOTIFY), NULL,
                                                CFNotificationSuspensionBehaviorDeliverImmediately);
                CFNotificationCenterAddObserver(center, NULL, LIBackboardStateChanged,
                                                CFSTR(LI_ISLAND_BACKBOARD_SAFEMODE_NOTIFY), NULL,
                                                CFNotificationSuspensionBehaviorDeliverImmediately);
                CFNotificationCenterAddObserver(center, NULL, LIBackboardStateChanged,
                                                CFSTR("com.apple.springboard.lockstate"), NULL,
                                                CFNotificationSuspensionBehaviorDeliverImmediately);
                [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
                                                                object:nil
                                                                 queue:nil
                                                            usingBlock:^(__unused NSNotification *note) {
                    dispatch_async(dispatch_get_main_queue(), ^{ LITickAll(); });
                }];

                NSUInteger budget = 8000;
                for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
                    if (![scene isKindOfClass:UIWindowScene.class]) continue;
                    for (UIWindow *win in ((UIWindowScene *)scene).windows) {
                        LIScanView(win, &budget);
                    }
                }
            });
        });
    }
}
