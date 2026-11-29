// ShortsFilter rules: pure functions (Foundation only), unit-tested on macOS (tests/RulesTests.m).
#import <Foundation/Foundation.h>

// Technical names found in a YouTube renderer description: "*.eml", "FE…", identifiers containing
// shorts/reel (with _ or -). Never words from titles. Deduplicated, in order, at most 40.
NSArray<NSString *> *SFTokens(NSString *description);

typedef NS_ENUM(NSInteger, SFDecision) {
    SFDecisionKeep,        // nothing to do (history page, history block, no Shorts)
    SFDecisionFilterItems  // contains Shorts: remove the Shorts items (SFItemsToRemove)
};

// Decision for a section (YTIShelfRenderer / YTIItemSectionRenderer) from its description.
SFDecision SFDecideSection(NSString *sectionDescription, BOOL onHistoryPage);

// An item is a Short: "shorts_video_cell.eml", "shorts_shelf.eml" or "…shorts-shelf-item-…", never a watch-history Short.
BOOL SFIsShortsItem(NSString *itemDescription);

// Indexes of the Shorts items. *removeSection = YES when only headers / dividers / tombstones (or nothing) would remain.
NSIndexSet *SFItemsToRemove(NSArray<NSString *> *itemDescriptions, BOOL *removeSection);

// A shelf made only of Shorts (its .eml names, all of them, are within shorts_video_cell / shelf_header / tombstone).
// Used when a section's items cannot be reached: only such a shelf is removed whole.
BOOL SFIsPureShortsShelf(NSString *sectionDescription);
