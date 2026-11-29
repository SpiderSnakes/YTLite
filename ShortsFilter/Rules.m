#import "Rules.h"

static const NSUInteger SFMaxTokens = 40;

// Markers seen on YouTube 21.47.6 (2026-11-29), plus the legacy shelf name used by YouTube Plus 3.x and
// YouMod. "shorts_24pt"-style icons (info panel, channel card) are NOT Shorts: only these markers count.
static NSString *const SFShortsCell = @"shorts_video_cell.eml";
static NSString *const SFShortsShelf = @"shorts_shelf.eml";                // legacy, not seen on 21.47.6
static NSString *const SFShortsShelfItem = @"shorts-shelf-item-";          // 035shorts-…, subscriptions-shorts-…
static NSString *const SFHistoryShortsItem = @"history-shorts-shelf-item"; // watched Shorts: keep them

static BOOL SFHasShortsMarker(NSString *d) {
    return [d containsString:SFShortsCell] || [d containsString:SFShortsShelf] || [d containsString:SFShortsShelfItem];
}

SFDecision SFDecideSection(NSString *sectionDescription, BOOL onHistoryPage) {
    if (onHistoryPage || [sectionDescription containsString:SFHistoryShortsItem]) return SFDecisionKeep;
    return SFHasShortsMarker(sectionDescription) ? SFDecisionFilterItems : SFDecisionKeep;
}

BOOL SFIsShortsItem(NSString *itemDescription) {
    return ![itemDescription containsString:SFHistoryShortsItem] && SFHasShortsMarker(itemDescription);
}

// Header, divider or tombstone: all its tokens are in this list (an item without tokens is not one).
static BOOL SFIsFillerItem(NSString *itemDescription) {
    static NSSet<NSString *> *filler;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ filler = [NSSet setWithArray:@[@"shelf_header.eml", @"cell_divider.eml", @"tombstone.eml"]]; });
    NSArray<NSString *> *tokens = SFTokens(itemDescription);
    return tokens.count > 0 && [[NSSet setWithArray:tokens] isSubsetOfSet:filler];
}

NSIndexSet *SFItemsToRemove(NSArray<NSString *> *itemDescriptions, BOOL *removeSection) {
    NSMutableIndexSet *remove = [NSMutableIndexSet indexSet];
    BOOL contentLeft = NO;
    for (NSUInteger i = 0; i < itemDescriptions.count; i++) {
        if (SFIsShortsItem(itemDescriptions[i])) [remove addIndex:i];
        else if (!SFIsFillerItem(itemDescriptions[i])) contentLeft = YES;
    }
    if (removeSection) *removeSection = !contentLeft;
    return remove;
}

BOOL SFIsPureShortsShelf(NSString *sectionDescription) {
    static NSRegularExpression *eml;
    static NSSet<NSString *> *allowed;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        eml = [NSRegularExpression regularExpressionWithPattern:@"[A-Za-z0-9_\\-]+\\.eml" options:0 error:nil];
        allowed = [NSSet setWithArray:@[SFShortsCell, @"shelf_header.eml", @"tombstone.eml"]];
    });
    // Every .eml name of the whole description (no token cap): one foreign cell makes the shelf mixed.
    __block BOOL pure = YES, hasShortsCell = NO;
    [eml enumerateMatchesInString:sectionDescription options:0 range:NSMakeRange(0, sectionDescription.length)
                       usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags flags, BOOL *stop) {
        NSString *name = [sectionDescription substringWithRange:m.range];
        if (![allowed containsObject:name]) { pure = NO; *stop = YES; }
        if ([name isEqualToString:SFShortsCell]) hasShortsCell = YES;
    }];
    return pure && hasShortsCell;
}

NSArray<NSString *> *SFTokens(NSString *description) {
    static NSRegularExpression *re;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // Alternatives in this order: a "*.eml" is matched whole before a "shorts_…" fragment can match.
        re = [NSRegularExpression regularExpressionWithPattern:
                  @"[A-Za-z0-9_\\-]+\\.eml|\\bFE[a-z_]+\\b|[A-Za-z0-9_\\-]*(?i:shorts|reel)[A-Za-z0-9_\\-]*"
                                                       options:0 error:nil];
    });
    NSMutableOrderedSet<NSString *> *tokens = [NSMutableOrderedSet orderedSet];
    [re enumerateMatchesInString:description options:0 range:NSMakeRange(0, description.length)
                      usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags flags, BOOL *stop) {
        NSString *t = [description substringWithRange:m.range];
        BOOL technical = [t hasSuffix:@".eml"] || [t hasPrefix:@"FE"]
                      || [t rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"_-"]].location != NSNotFound;
        if (technical) [tokens addObject:t];
        if (tokens.count >= SFMaxTokens) *stop = YES;
    }];
    return tokens.array;
}
