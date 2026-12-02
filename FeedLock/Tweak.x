// FeedLock — serializes YouTube Plus 6.0's feed filter, +[FeedManager elementDataForRenderer:data:].
// YouTube calls it from its parallel element preparation (dispatch_apply threads), and it reads and writes a
// static cache with no lock: about 4% of launches crash 3–4 s in (dayanch96/YTLite#864). A recursive lock
// around the call removes the race. Drop this tweak once a YouTube Plus release fixes #864.
// Launch argument -flMode off: no hook (to compare with and without the lock).
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <mach-o/dyld.h>

@interface FeedManager : NSObject
+ (id)elementDataForRenderer:(id)renderer data:(id)data;
@end

static NSRecursiveLock *gLock;

%hook FeedManager
+ (id)elementDataForRenderer:(id)renderer data:(id)data {
    [gLock lock];
    @try { return %orig; }
    @finally { [gLock unlock]; }
}
%end

// The class is found by its class method among the classes of YTLite.dylib: FeedManager has class methods only,
// and YouTube Plus encrypts some of its strings, so the class name is not relied upon.
static Class FLFindFeedManager(void) {
    SEL sel = @selector(elementDataForRenderer:data:);
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *path = _dyld_get_image_name(i);
        if (!path || !strstr(path, "/YTLite.dylib")) continue;
        unsigned int n = 0;
        const char **names = objc_copyClassNamesForImage(path, &n);
        Class found = Nil;
        for (unsigned int k = 0; k < n && !found; k++) {
            Class c = objc_getClass(names[k]);
            if (!c) continue;
            unsigned int m = 0;
            Method *ms = class_copyMethodList(object_getClass(c), &m); // class methods
            for (unsigned int j = 0; j < m; j++) if (method_getName(ms[j]) == sel) { found = c; break; }
            free(ms);
        }
        free(names);
        return found;
    }
    return Nil;
}

%ctor {
    if ([[[NSUserDefaults standardUserDefaults] stringForKey:@"flMode"] isEqualToString:@"off"]) {
        NSLog(@"[FL] off (-flMode off)");
        return;
    }
    Class fm = FLFindFeedManager();
    if (!fm) { NSLog(@"[FL] inactive: FeedManager not found"); return; }
    gLock = [NSRecursiveLock new];
    %init(FeedManager = fm);
    NSLog(@"[FL] lock on %s", class_getName(fm));
}
