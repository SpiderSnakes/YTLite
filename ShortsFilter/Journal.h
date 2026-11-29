// ShortsFilter log: Documents/ShortsFilter.log in the app container (2 MB max) + NSLog "[SF]".
// Pull it with: xcrun devicectl device copy from --domain-type appDataContainer --source Documents/ShortsFilter.log …
#import <Foundation/Foundation.h>

void SFLogReset(void);                                   // empties the log (launch argument -sfLogReset YES)
void SFLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
