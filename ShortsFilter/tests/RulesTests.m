// ShortsFilter rule tests, built and run on macOS:
//   clang -fobjc-arc -framework Foundation -I .. ../Rules.m RulesTests.m -o rules-tests && ./rules-tests
#import <Foundation/Foundation.h>
#import "Rules.h"

static int passes = 0, failures = 0;
#define CHECK(cond, name) do { \
    if (cond) passes++; \
    else { failures++; fprintf(stderr, "FAIL %s (%s:%d)\n", name, __FILE__, __LINE__); } \
} while (0)

// --- SFTokens: what the log keeps from a description (technical names only) ---

static void testTokensKeepsTechnicalNames(void) {
    NSString *d = @"<YTIItemSectionRenderer 0x1>: { contents { element_renderer { type: \"shorts_shelf.eml|9f3a\" } }"
                  @" section_identifier: \"history-shorts-shelf-item\" browse_id: \"FEhistory\""
                  @" icon: \"youtube_shorts_24_cairo\" }";
    NSArray<NSString *> *t = SFTokens(d);
    CHECK([t containsObject:@"shorts_shelf.eml"], "eml kept whole");
    CHECK([t containsObject:@"history-shorts-shelf-item"], "history marker kept");
    CHECK([t containsObject:@"FEhistory"], "page id kept");
    CHECK([t containsObject:@"youtube_shorts_24_cairo"], "Shorts icon kept");
    CHECK(![t containsObject:@"shorts_shelf"], "no partial duplicate of the eml");
}

static void testTokensDropsTitleWords(void) {
    NSString *d = @"title: \"My favourite Shorts #shorts reel FEATURES\" video_lockup.eml";
    NSArray<NSString *> *t = SFTokens(d);
    CHECK([t isEqualToArray:@[@"video_lockup.eml"]], "no title words (Shorts, #shorts, reel, FEATURES)");
}

static void testTokensDedupesAndCaps(void) {
    NSMutableString *d = [NSMutableString stringWithString:@"a.eml a.eml a.eml "];
    for (int i = 0; i < 100; i++) [d appendFormat:@"cell_%d.eml ", i];
    NSArray<NSString *> *t = SFTokens(d);
    CHECK([[t firstObject] isEqualToString:@"a.eml"], "order of appearance kept");
    CHECK([[t filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF == 'a.eml'"]] count] == 1, "deduplicated");
    CHECK(t.count == 40, "capped at 40 tokens");
}

// --- Decisions: fixtures built from the tokens logged on 2026-11-29 (YouTube 21.47.6, observe mode) ---

static NSString *const kHomeShortsShelf = @"<YTIShelfRenderer>: shorts_video_cell.eml 035shorts-shelf-item-AAAAAAAAAA1"
    @" 035shorts-shelf-item-AAAAAAAAAA2 shelf_header.eml tombstone.eml SHELF_PADDING_STYLE_INSET_REEL_STACKABLE";
static NSString *const kHistoryDay = @"<YTIItemSectionRenderer>: shelf_header.eml panel_header.eml list_item.eml"
    @" history-shorts-shelf-item-HHHHHHHHHH1 history-shorts-shelf-item-HHHHHHHHHH2";
static NSString *const kSearchInfoPanel = @"<YTIItemSectionRenderer>: cell_divider.eml n5single_item_information_panel.eml"
    @" shorts_18pt shorts_empty_18pt shorts_24pt youtube_shorts_waveform_24pt";
static NSString *const kSearchChannelCard = @"<YTIShelfRenderer>: compact_channel.eml n4subscribe_menu_notifications.eml"
    @" horizontal_shelf.eml shorts_24pt shelf_header.eml";
static NSString *const kPlainVideos = @"<YTIItemSectionRenderer>: n4video_lockup_with_attachment.eml grid_video_wrapper.eml";
static NSString *const kShortsItem = @"shorts_video_cell.eml 035shorts-shelf-item-SSSSSSSSSS1";
static NSString *const kVideoItem = @"list_item.eml";

static void testHistoryPageKeepsEverything(void) {
    CHECK(SFDecideSection(kHomeShortsShelf, YES) == SFDecisionKeep, "history page: nothing touched");
}

static void testHistoryMarkerKeepsShelf(void) {
    CHECK(SFDecideSection(kHistoryDay, NO) == SFDecisionKeep, "history block kept even if the page is not recognised");
    CHECK(!SFIsShortsItem(@"history-shorts-shelf-item-HHHHHHHHHH1"), "a watch-history Short is never removed");
}

static void testHomeShortsShelfRemoved(void) {
    CHECK(SFDecideSection(kHomeShortsShelf, NO) == SFDecisionFilterItems, "home Shorts shelf must be filtered");
    BOOL removeSection = NO;
    NSIndexSet *idx = SFItemsToRemove(@[kShortsItem, kShortsItem, kShortsItem], &removeSection);
    CHECK(idx.count == 3, "every Short of the shelf removed");
    CHECK(removeSection, "empty shelf → removed");
}

static void testMixedBlockKeepsVideos(void) {
    BOOL removeSection = YES;
    NSIndexSet *idx = SFItemsToRemove(@[@"shelf_header.eml", kVideoItem, kShortsItem], &removeSection);
    CHECK([idx isEqualToIndexSet:[NSIndexSet indexSetWithIndex:2]], "only the Short is removed");
    CHECK(!removeSection, "the block keeps its video");
}

static void testSectionLeftWithHeaderOnlyIsRemoved(void) {
    BOOL removeSection = NO;
    NSIndexSet *idx = SFItemsToRemove(@[@"shelf_header.eml", @"cell_divider.eml", kShortsItem], &removeSection);
    CHECK([idx isEqualToIndexSet:[NSIndexSet indexSetWithIndex:2]], "the Short is removed");
    CHECK(removeSection, "only a header and a divider left → block removed, no orphan header");
}

static void testEmptyItemListRemovesSection(void) {
    BOOL removeSection = NO;
    SFItemsToRemove(@[], &removeSection);
    CHECK(removeSection, "Shorts section without an item list → removed");
}

static void testShortsIconsAreNotShorts(void) {
    CHECK(SFDecideSection(kSearchInfoPanel, NO) == SFDecisionKeep, "info panel with Shorts icons kept");
    CHECK(SFDecideSection(kSearchChannelCard, NO) == SFDecisionKeep, "channel card kept");
}

static void testPlainVideoSectionKept(void) {
    CHECK(SFDecideSection(kPlainVideos, NO) == SFDecisionKeep, "plain video section kept (no item scan)");
    CHECK(!SFIsShortsItem(kVideoItem), "a video is not a Short");
}

static void testPureShortsShelfDetected(void) {
    CHECK(SFIsPureShortsShelf(kHomeShortsShelf), "home Shorts shelf (items unreachable) is a pure Shorts shelf");
}

static void testMixedShelfIsNotPure(void) {
    CHECK(!SFIsPureShortsShelf(@"<YTIShelfRenderer>: grid_video_wrapper.eml shorts_video_cell.eml shelf_header.eml"),
          "shelf mixing videos and a Short is not pure: kept when its items are unreachable");
    CHECK(!SFIsPureShortsShelf(kHistoryDay), "history day is not a pure Shorts shelf");
    CHECK(!SFIsPureShortsShelf(kPlainVideos), "plain videos are not a pure Shorts shelf");
}

static void testPureShelfCheckSeesPastTokenCap(void) {
    NSMutableString *d = [NSMutableString stringWithString:@"shorts_video_cell.eml shelf_header.eml "];
    for (int i = 0; i < 60; i++) [d appendFormat:@"035shorts-shelf-item-X%d ", i];
    [d appendString:@"grid_video_wrapper.eml"];
    CHECK(!SFIsPureShortsShelf(d), "a video cell after 60 Shorts still makes the shelf mixed");
}

static void testTombstoneIsFiller(void) {
    BOOL removeSection = NO;
    SFItemsToRemove(@[kShortsItem, @"tombstone.eml"], &removeSection);
    CHECK(removeSection, "only a tombstone left → shelf removed");
}

static void testLegacyShortsShelfMarker(void) {
    CHECK(SFDecideSection(@"<YTIItemSectionRenderer>: shorts_shelf.eml shelf_header.eml", NO) == SFDecisionFilterItems,
          "legacy shorts_shelf.eml marker is a Shorts marker");
    CHECK(SFIsShortsItem(@"shorts_shelf.eml"), "legacy shorts_shelf.eml item is a Short");
}

int main(void) {
    @autoreleasepool {
        testTokensKeepsTechnicalNames();
        testTokensDropsTitleWords();
        testTokensDedupesAndCaps();
        testHistoryPageKeepsEverything();
        testHistoryMarkerKeepsShelf();
        testHomeShortsShelfRemoved();
        testMixedBlockKeepsVideos();
        testSectionLeftWithHeaderOnlyIsRemoved();
        testEmptyItemListRemovesSection();
        testShortsIconsAreNotShorts();
        testPlainVideoSectionKept();
        testPureShortsShelfDetected();
        testMixedShelfIsNotPure();
        testPureShelfCheckSeesPastTokenCap();
        testTombstoneIsFiller();
        testLegacyShortsShelfMarker();
    }
    printf("%d checks passed, %d failed\n", passes, failures);
    return failures ? 1 : 0;
}
