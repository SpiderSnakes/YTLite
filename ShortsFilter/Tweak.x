// ShortsFilter — hides Shorts everywhere except the watch history, by removing Shorts sections from the data
// before they are displayed. Approach inspired by YouMod (Tonwalter888/YouMod); code written from scratch.
// Mode (launch argument -sfMode): active (default) | observe (removes nothing, logs) | off.
// Other launch arguments: -sfLog YES (log in active mode), -sfLogReset YES, -sfPage <name> (label of the launch).
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Rules.h"
#import "Journal.h"

@interface YTInnerTubeCollectionViewController : UIViewController
- (void)addSectionsFromArray:(NSArray *)array;
- (void)displaySectionsWithReloadingSectionControllerByRenderer:(id)renderer;
@end

typedef NS_ENUM(NSInteger, SFMode) { SFModeOff, SFModeObserve, SFModeActive };
static SFMode gMode = SFModeActive;
static BOOL gLog = NO;

static id SFValue(id obj, NSString *key) {
    @try { return [obj valueForKey:key]; } @catch (NSException *e) { return nil; }
}

// --- Observe mode (diagnostic) -----------------------------------------------------------------

// Page identifier ("FE…") carried by an object: NSString, navigation endpoint or browse endpoint.
static NSString *SFBrowseIdIn(id v) {
    if ([v isKindOfClass:[NSString class]]) return [v hasPrefix:@"FE"] ? v : nil;
    if ([v respondsToSelector:@selector(browseId)]) return SFBrowseIdIn(SFValue(v, @"browseId"));
    if ([v respondsToSelector:NSSelectorFromString(@"browseEndpoint")]) return SFBrowseIdIn(SFValue(v, @"browseEndpoint"));
    return nil;
}

// Parent view controller chain; for each one, the "browse/endpoint" ivars that carry an FE… identifier.
// The first time a class is seen, its candidate ivar names are logged.
static NSString *SFPageInfo(UIViewController *vc) {
    static NSMutableSet<Class> *seen;
    if (!seen) seen = [NSMutableSet set];
    NSMutableArray<NSString *> *chain = [NSMutableArray array];
    for (UIViewController *c = vc; c && chain.count < 10; c = c.parentViewController) {
        NSMutableArray<NSString *> *found = [NSMutableArray array];
        NSMutableArray<NSString *> *names = [NSMutableArray array];
        for (Class k = c.class; k && k != [UIViewController class]; k = class_getSuperclass(k)) {
            unsigned int n = 0;
            Ivar *ivars = class_copyIvarList(k, &n);
            for (unsigned int i = 0; i < n; i++) {
                NSString *name = @(ivar_getName(ivars[i]));
                const char *type = ivar_getTypeEncoding(ivars[i]);
                if (!type || type[0] != '@') continue;
                NSString *lower = name.lowercaseString;
                if (![lower containsString:@"browse"] && ![lower containsString:@"endpoint"]) continue;
                [names addObject:name];
                NSString *fe = SFBrowseIdIn(SFValue(c, name));
                if (fe) [found addObject:[NSString stringWithFormat:@"%@=%@", name, fe]];
            }
            free(ivars);
        }
        if (![seen containsObject:c.class]) {
            [seen addObject:c.class];
            SFLog(@"  ivars %@ : %@", NSStringFromClass(c.class), [names componentsJoinedByString:@" "]);
        }
        [chain addObject:found.count ? [NSString stringWithFormat:@"%@{%@}", NSStringFromClass(c.class),
                                        [found componentsJoinedByString:@","]] : NSStringFromClass(c.class)];
    }
    return [chain componentsJoinedByString:@" < "];
}

static BOOL SFHasShortsToken(NSArray<NSString *> *tokens) {
    for (NSString *t in tokens) {
        NSString *l = t.lowercaseString;
        if ([l containsString:@"shorts"] || [l containsString:@"reel"]) return YES;
    }
    return NO;
}

// Item list of a section: contentsArray (item section) or the items of its horizontal list (shelf).
static id SFItems(id section) {
    return [section respondsToSelector:NSSelectorFromString(@"contentsArray")] ? SFValue(section, @"contentsArray")
         : SFValue(SFValue(SFValue(section, @"content"), @"horizontalListRenderer"), @"itemsArray");
}

static void SFObserve(UIViewController *vc, NSString *entry, NSArray *sections) {
    SFLog(@"%@ %@ sections=%lu page=%@", entry, NSStringFromClass(vc.class), (unsigned long)sections.count, SFPageInfo(vc));
    [sections enumerateObjectsUsingBlock:^(id s, NSUInteger i, BOOL *stop) {
        NSArray<NSString *> *tokens = SFTokens([s description]);
        SFLog(@"  [%lu] %@ %@", (unsigned long)i, NSStringFromClass([s class]), [tokens componentsJoinedByString:@" "]);
        if (!SFHasShortsToken(tokens)) return;
        [SFItems(s) enumerateObjectsUsingBlock:^(id item, NSUInteger j, BOOL *stop2) {
            SFLog(@"    (%lu) %@", (unsigned long)j, [SFTokens([item description]) componentsJoinedByString:@" "]);
        }];
    }];
}

// --- Active mode (filter) ----------------------------------------------------------------------

// Page identifier read on YouTube 21.47.6: _browseIdentifier (YTAppCollectionViewController) or _browseId
// (parent YTSectionListViewController); "FEhistory" on the watch history page.
static NSString *SFBrowseId(UIViewController *vc) {
    for (UIViewController *c = vc; c; c = c.parentViewController) {
        for (NSString *key in @[@"_browseIdentifier", @"_browseId"]) {
            if (!class_getInstanceVariable(c.class, key.UTF8String)) continue;
            id v = SFValue(c, key);
            if ([v isKindOfClass:[NSString class]] && [v length]) return v;
        }
    }
    return nil;
}

// Sections already checked and free of Shorts (weak references): addSectionsFromArray: then displaySections…
// pass the same objects again, and -description is expensive (~20 ms per history section).
static NSHashTable *SFCleanSections(void) {
    static NSHashTable *clean;
    if (!clean) clean = [NSHashTable weakObjectsHashTable];
    return clean;
}

static NSArray *SFFilterSections(UIViewController *vc, NSArray *sections) {
    if (!sections.count) return sections;
    CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
    NSString *browseId = SFBrowseId(vc);
    BOOL history = [browseId isEqualToString:@"FEhistory"];
    NSMutableIndexSet *drop = [NSMutableIndexSet indexSet];
    __block NSUInteger removedItems = 0, checked = 0, mixedKept = 0;
    NSHashTable *clean = SFCleanSections();
    if (!history) [sections enumerateObjectsUsingBlock:^(id s, NSUInteger i, BOOL *stop) {
        if ([clean containsObject:s]) return;
        checked++;
        NSString *description = [s description];
        if (SFDecideSection(description, NO) == SFDecisionKeep) { [clean addObject:s]; return; }
        id list = SFItems(s);
        if (![list isKindOfClass:[NSMutableArray class]]) {
            // Items unreachable or read-only (e.g. the home Shorts shelf): drop the section only if it is Shorts alone.
            if (SFIsPureShortsShelf(description)) [drop addIndex:i];
            else { mixedKept++; [clean addObject:s]; }
            return;
        }
        NSMutableArray *items = list;
        NSMutableArray<NSString *> *descriptions = [NSMutableArray arrayWithCapacity:items.count];
        for (id item in items) [descriptions addObject:[item description]];
        BOOL removeSection = NO;
        NSIndexSet *idx = SFItemsToRemove(descriptions, &removeSection);
        if (removeSection) { [drop addIndex:i]; return; }
        if (idx.count) { [items removeObjectsAtIndexes:idx]; removedItems += idx.count; }
        [clean addObject:s];
    }];
    if (gLog)
        SFLog(@"filter %@ page=%@ sections=%lu checked=%lu removed=%lu items=%lu mixedKept=%lu %.1f ms",
              NSStringFromClass(vc.class), browseId ?: @"?", (unsigned long)sections.count, (unsigned long)checked,
              (unsigned long)drop.count, (unsigned long)removedItems, (unsigned long)mixedKept,
              (CFAbsoluteTimeGetCurrent() - t0) * 1000);
    if (!drop.count) return sections;
    NSMutableArray *kept = [sections mutableCopy];
    [kept removeObjectsAtIndexes:drop];
    return kept;
}

// --- Hooks -------------------------------------------------------------------------------------

%hook YTInnerTubeCollectionViewController
- (void)addSectionsFromArray:(NSArray *)array {
    if (gMode == SFModeObserve) { SFObserve(self, @"add", array); %orig; return; }
    %orig(SFFilterSections(self, array));
}
- (void)displaySectionsWithReloadingSectionControllerByRenderer:(id)renderer {
    NSArray *sections = SFValue(self, @"_sectionRenderers");
    if (gMode == SFModeObserve) {
        if (sections) SFObserve(self, @"display", sections);
        else SFLog(@"display %@ : no _sectionRenderers", NSStringFromClass([self class]));
    } else if (sections) {
        NSArray *filtered = SFFilterSections(self, sections);
        if (filtered != sections) {
            @try { [self setValue:[filtered mutableCopy] forKey:@"_sectionRenderers"]; }
            @catch (NSException *e) { SFLog(@"_sectionRenderers not writable: %@", e.reason); }
        }
    }
    %orig;
}
%end

%ctor {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSString *mode = [d stringForKey:@"sfMode"];
    gMode = [mode isEqualToString:@"off"] ? SFModeOff : [mode isEqualToString:@"observe"] ? SFModeObserve : SFModeActive;
    gLog = [d boolForKey:@"sfLog"];
    if ([d boolForKey:@"sfLogReset"]) SFLogReset();
    if (gMode == SFModeObserve || gLog)
        SFLog(@"=== launch %@ mode=%@ page=%@", [NSDate date], mode ?: @"active", [d stringForKey:@"sfPage"] ?: @"?");
    if (gMode != SFModeOff) %init;
}
