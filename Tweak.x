#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>

// ============================================================================
// Safe Runtime Helpers
// ============================================================================

static BOOL safeBool(id obj, const char *selName) {
    if (!obj || !selName) return NO;
    SEL sel = sel_registerName(selName);
    if (![obj respondsToSelector:sel]) return NO;
    Method m = class_getInstanceMethod(object_getClass(obj), sel);
    if (!m) return NO;
    char retType[8] = {0};
    method_getReturnType(m, retType, sizeof(retType));
    // Strictly require BOOL ('B') or char ('c') return encoding to avoid
    // misinterpreting NSString*/NSNumber*/NSInteger selectors (e.g. isAd on search cards).
    if (retType[0] != 'B' && retType[0] != 'c') return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(obj, sel);
}

static NSInteger safeInt(id obj, const char *selName, NSInteger fallback) {
    if (!obj || !selName) return fallback;
    SEL sel = sel_registerName(selName);
    if (![obj respondsToSelector:sel]) return fallback;
    Method m = class_getInstanceMethod(object_getClass(obj), sel);
    if (!m) return fallback;
    char retType[8] = {0};
    method_getReturnType(m, retType, sizeof(retType));
    switch (retType[0]) {
        case 'q':
            return (NSInteger)((long (*)(id, SEL))objc_msgSend)(obj, sel);
        case 'Q':
            return (NSInteger)((unsigned long (*)(id, SEL))objc_msgSend)(obj, sel);
        case 'i':
            return (NSInteger)((int (*)(id, SEL))objc_msgSend)(obj, sel);
        case 'I':
            return (NSInteger)((unsigned int (*)(id, SEL))objc_msgSend)(obj, sel);
        case 's':
            return (NSInteger)((short (*)(id, SEL))objc_msgSend)(obj, sel);
        case 'S':
            return (NSInteger)((unsigned short (*)(id, SEL))objc_msgSend)(obj, sel);
        default:
            return fallback;
    }
}

static id safeObj(id obj, const char *selName) {
    if (!obj || !selName) return nil;
    SEL sel = sel_registerName(selName);
    if (![obj respondsToSelector:sel]) return nil;
    Method m = class_getInstanceMethod(object_getClass(obj), sel);
    if (!m) return nil;
    char retType[8] = {0};
    method_getReturnType(m, retType, sizeof(retType));
    if (retType[0] != '@') return nil;
    return ((id (*)(id, SEL))objc_msgSend)(obj, sel);
}

// ============================================================================
// Layer 1: Strict Ad Detection
// ============================================================================

static BOOL isPineAdItem(id item) {
    if (!item) return NO;

    // Primary high-confidence ad flags on AWEAwemeModel
    if (safeBool(item, "isAds")) return YES;
    if (safeBool(item, "isSoftAds")) return YES;
    if (safeBool(item, "isAdsOrPseudoAds")) return YES;
    if (safeObj(item, "originAdInfo") != nil) return YES;
    if (safeObj(item, "adStoryVideo") != nil) return YES;
    if (safeBool(item, "withPromotionalMusic")) return YES;

    id branded = safeObj(item, "brandedContentAccounts");
    if ([branded isKindOfClass:[NSArray class]] && [(NSArray *)branded count] > 0) {
        return YES;
    }

    // Protobuf / mid-insert models (AwemeStruct*, PineDramaMidInsertFeedItem)
    if (safeBool(item, "isAd")) return YES;

    SEL hasRawSel = sel_registerName("hasRawAdData");
    if ([item respondsToSelector:hasRawSel]) {
        if (safeBool(item, "hasRawAdData")) return YES;
    } else {
        id rawAd = safeObj(item, "rawAdData");
        if ([rawAd isKindOfClass:[NSString class]]) {
            if ([(NSString *)rawAd length] > 0) return YES;
        } else if (rawAd != nil) {
            return YES;
        }
    }

    // Lemon8 / promo card-insert check via AWEFeedCardInsertInfoModel (`card`)
    id card = safeObj(item, "card");
    if (card != nil) {
        NSInteger cardType = safeInt(card, "cardType", -1);
        if (cardType == 9) return YES;

        NSInteger awemeType = safeInt(item, "awemeType", -1);
        NSInteger cardImplType = safeInt(card, "cardImplType", -1);
        if (awemeType == 105 && cardImplType == 2 &&
            (cardType == 40 || cardType == 105 || cardType == 114)) {
            return YES;
        }
    }

    return NO;
}

// ============================================================================
// Layer 2: Feed & Short-Drama List Filtering Helper
// ============================================================================

static id filterAdItems(NSArray *items, NSString *tag, BOOL keepMutable) {
    if (!items || ![items isKindOfClass:[NSArray class]] || items.count == 0) {
        return items;
    }

    NSMutableArray *kept = [NSMutableArray arrayWithCapacity:items.count];
    NSUInteger removed = 0;
    for (id obj in items) {
        if (isPineAdItem(obj)) {
            removed++;
        } else {
            [kept addObject:obj];
        }
    }

    if (removed > 0) {
        NSLog(@"[PineNoAds] %@: removed %lu ads (%lu -> %lu)",
              tag,
              (unsigned long)removed,
              (unsigned long)items.count,
              (unsigned long)kept.count);
        return keepMutable ? kept : [kept copy];
    }

    if (keepMutable && ![items isKindOfClass:[NSMutableArray class]]) {
        return [items mutableCopy];
    }
    return items;
}

// ============================================================================
// Layer 2: Feed, Short-Drama & TopView/Splash List Hooks
// ============================================================================

%hook TTKFeedShortDramaPbResponseSerializer

- (id)ttk_normalizedAwemeList:(id)arg1 {
    id res = %orig;
    if ([res isKindOfClass:[NSArray class]]) {
        BOOL isMut = [res isKindOfClass:[NSMutableArray class]];
        return filterAdItems((NSArray *)res, @"TTKFeedShortDramaPbResponseSerializer.ttk_normalizedAwemeList:", isMut);
    }
    return res;
}

%end

%hook TTKFeedBaseResponseModel

- (void)setAwemeList:(NSArray *)awemeList {
    NSArray *filtered = filterAdItems(awemeList, @"TTKFeedBaseResponseModel.setAwemeList:", NO);
    %orig(filtered);
}

- (NSArray *)awemeList {
    NSArray *orig = %orig;
    return filterAdItems(orig, @"TTKFeedBaseResponseModel.awemeList", NO);
}

%end

%hook AWEAwemeResponseModel

- (void)setAwemeList:(NSArray *)awemeList {
    NSArray *filtered = filterAdItems(awemeList, @"AWEAwemeResponseModel.setAwemeList:", NO);
    %orig(filtered);
}

- (NSArray *)awemeList {
    NSArray *orig = %orig;
    return filterAdItems(orig, @"AWEAwemeResponseModel.awemeList", NO);
}

- (NSArray *)awesomeSplashList {
    NSArray *orig = %orig;
    if (orig.count > 0) {
        NSLog(@"[PineNoAds] AWEAwemeResponseModel.awesomeSplashList: cleared %lu splash items",
              (unsigned long)orig.count);
    }
    return @[];
}

%end

%hook TTKPineDramaTabPreloadCacheModel

- (void)setAwemeList:(NSArray *)awemeList {
    NSArray *filtered = filterAdItems(awemeList, @"TTKPineDramaTabPreloadCacheModel.setAwemeList:", NO);
    %orig(filtered);
}

- (NSArray *)awemeList {
    NSArray *orig = %orig;
    return filterAdItems(orig, @"TTKPineDramaTabPreloadCacheModel.awemeList", NO);
}

%end

%hook TTKFeedBaseDataController

- (id)transferAwemeListIfNeededWithArray:(id)array {
    id res = %orig;
    if ([res isKindOfClass:[NSArray class]]) {
        BOOL isMut = [res isKindOfClass:[NSMutableArray class]];
        return filterAdItems((NSArray *)res, @"TTKFeedBaseDataController.transferAwemeListIfNeededWithArray:", isMut);
    }
    return res;
}

%end

%hook AWEHotListDataController

- (id)transferAwemeListIfNeededWithArray:(id)array {
    id res = %orig;
    if ([res isKindOfClass:[NSArray class]]) {
        BOOL isMut = [res isKindOfClass:[NSMutableArray class]];
        return filterAdItems((NSArray *)res, @"AWEHotListDataController.transferAwemeListIfNeededWithArray:", isMut);
    }
    return res;
}

- (id)transferAwemeListIfNeededWithArray:(id)array pullType:(NSInteger)pullType {
    id res = %orig;
    if ([res isKindOfClass:[NSArray class]]) {
        BOOL isMut = [res isKindOfClass:[NSMutableArray class]];
        return filterAdItems((NSArray *)res, @"AWEHotListDataController.transferAwemeListIfNeededWithArray:pullType:", isMut);
    }
    return res;
}

%end

// ============================================================================
// Layer 3: Short-Drama Episode-Switching & Blocking Ads
// ============================================================================

%hook TTKFeedShortDramaDataController

- (BOOL)needCommercialized {
    return NO;
}

%end

%hook TTKPaidContentSeriesDetailVideoListDataController

- (BOOL)enableAd {
    return NO;
}

%end

%hook AWEDramaBlockAdConfigModel

- (BOOL)isBlockType {
    return NO;
}

- (NSInteger)dramaBlockTime {
    return 0;
}

- (NSInteger)clickActionDuration {
    return 0;
}

%end

%hook TTKCommerceDramaBlockAdConfig

- (NSInteger)countdownDuration {
    return 0;
}

- (NSInteger)clickActionDuration {
    return 0;
}

%end

%hook TTKFeedShortDramaBlockLimitFreeComponent

- (BOOL)shouldBlockPlayAction {
    return NO;
}

%end

// ============================================================================
// Layer 4: Mid-Roll Ads
// ============================================================================

%hook TTKCommerceMidRollDataManager

+ (BOOL)isShouldShowMidRoll:(id)arg1 {
    return NO;
}

%end

%hook TTKCommerceInteractionMidRollLongVideoManager

- (void)requestMidRollAd {
    NSLog(@"[PineNoAds] Blocked TTKCommerceInteractionMidRollLongVideoManager.requestMidRollAd");
}

- (void)replaceMidRollAd {
    NSLog(@"[PineNoAds] Blocked TTKCommerceInteractionMidRollLongVideoManager.replaceMidRollAd");
}

%end

%hook TTKCommerceInteractionMidRollAdManager

- (BOOL)shouldShowSkipCountDown {
    return NO;
}

%end

// ============================================================================
// Swift-Mangled Class Groups (Bound Dynamically via objc_getClass)
// ============================================================================

%group SwiftShortDramaInnerFeedAdResponseModel
%hook TTKShortDramaInnerFeedAdResponseModel

- (NSArray *)awemeList {
    NSArray *orig = %orig;
    if (orig.count > 0) {
        NSLog(@"[PineNoAds] TTKShortDramaInnerFeedAdResponseModel.awemeList: cleared %lu ads",
              (unsigned long)orig.count);
    }
    return @[];
}

- (void)setAwemeList:(NSArray *)awemeList {
    if (awemeList.count > 0) {
        NSLog(@"[PineNoAds] TTKShortDramaInnerFeedAdResponseModel.setAwemeList: cleared %lu ads",
              (unsigned long)awemeList.count);
    }
    %orig(@[]);
}

%end
%end

%group SwiftDramaTabPreloadModel
%hook TTKDramaTabPreloadModel

- (void)setAwemeList:(NSArray *)awemeList {
    NSArray *filtered = filterAdItems(awemeList, @"TTKDramaTabPreloadModel.setAwemeList:", NO);
    %orig(filtered);
}

- (NSArray *)awemeList {
    NSArray *orig = %orig;
    return filterAdItems(orig, @"TTKDramaTabPreloadModel.awemeList", NO);
}

%end
%end

%group SwiftDramaTabPreloadCacheModel
%hook TTKDramaTabPreloadCacheModel

- (void)setAwemeList:(NSArray *)awemeList {
    NSArray *filtered = filterAdItems(awemeList, @"TTKDramaTabPreloadCacheModel.setAwemeList:", NO);
    %orig(filtered);
}

- (NSArray *)awemeList {
    NSArray *orig = %orig;
    return filterAdItems(orig, @"TTKDramaTabPreloadCacheModel.awemeList", NO);
}

%end
%end

%group SwiftTopviewPlayerPreloadManager
%hook TopviewPlayerPreloadManager

- (void)createSplashPreloadVideoControllerWith:(id)arg1 {
    NSLog(@"[PineNoAds] Blocked TopviewPlayerPreloadManager.createSplashPreloadVideoControllerWith:");
}

- (void)preloadSplashPlay {
    NSLog(@"[PineNoAds] Blocked TopviewPlayerPreloadManager.preloadSplashPlay");
}

%end
%end

// ============================================================================
// Constructor
// ============================================================================

%ctor {
    NSLog(@"[PineNoAds] Loaded into %@", NSBundle.mainBundle.bundleIdentifier);
    %init;

    Class innerAdRespCls = objc_getClass("_TtC21TikTokMicroSeriesImpl37TTKShortDramaInnerFeedAdResponseModel");
    if (innerAdRespCls != Nil) {
        %init(SwiftShortDramaInnerFeedAdResponseModel,
              TTKShortDramaInnerFeedAdResponseModel = innerAdRespCls);
    } else {
        NSLog(@"[PineNoAds] Optional Swift class missing: _TtC21TikTokMicroSeriesImpl37TTKShortDramaInnerFeedAdResponseModel");
    }

    Class tabPreloadCls = objc_getClass("_TtC21TikTokMicroSeriesImpl23TTKDramaTabPreloadModel");
    if (tabPreloadCls != Nil) {
        %init(SwiftDramaTabPreloadModel,
              TTKDramaTabPreloadModel = tabPreloadCls);
    } else {
        NSLog(@"[PineNoAds] Optional Swift class missing: _TtC21TikTokMicroSeriesImpl23TTKDramaTabPreloadModel");
    }

    Class tabPreloadCacheCls = objc_getClass("_TtC21TikTokMicroSeriesImpl28TTKDramaTabPreloadCacheModel");
    if (tabPreloadCacheCls != Nil) {
        %init(SwiftDramaTabPreloadCacheModel,
              TTKDramaTabPreloadCacheModel = tabPreloadCacheCls);
    } else {
        NSLog(@"[PineNoAds] Optional Swift class missing: _TtC21TikTokMicroSeriesImpl28TTKDramaTabPreloadCacheModel");
    }

    Class topviewPreloadCls = objc_getClass("_TtC18TikTokCommerceImpl27TopviewPlayerPreloadManager");
    if (topviewPreloadCls != Nil) {
        %init(SwiftTopviewPlayerPreloadManager,
              TopviewPlayerPreloadManager = topviewPreloadCls);
    } else {
        NSLog(@"[PineNoAds] Optional Swift class missing: _TtC18TikTokCommerceImpl27TopviewPlayerPreloadManager");
    }
}
