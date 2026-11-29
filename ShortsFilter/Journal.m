#import "Journal.h"

static const unsigned long long SFLogMaxBytes = 2 * 1024 * 1024;

static NSString *SFLogPath(void) {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return [docs stringByAppendingPathComponent:@"ShortsFilter.log"];
}

static dispatch_queue_t SFLogQueue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("com.spidersnake.shortsfilter.log", DISPATCH_QUEUE_SERIAL); });
    return q;
}

void SFLogReset(void) {
    dispatch_sync(SFLogQueue(), ^{ [[NSFileManager defaultManager] removeItemAtPath:SFLogPath() error:nil]; });
}

void SFLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSLog(@"[SF] %@", line);
    dispatch_async(SFLogQueue(), ^{
        NSString *path = SFLogPath();
        NSFileManager *fm = [NSFileManager defaultManager];
        if ([[fm attributesOfItemAtPath:path error:nil] fileSize] > SFLogMaxBytes) return; // full: stop writing
        if (![fm fileExistsAtPath:path]) [fm createFileAtPath:path contents:nil attributes:nil];
        NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:path];
        [h seekToEndOfFile];
        [h writeData:[[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
        [h closeFile];
    });
}
