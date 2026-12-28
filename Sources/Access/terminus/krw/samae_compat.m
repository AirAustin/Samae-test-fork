#import "samae_compat.h"

#import "grabkernel.h"
#import "kpf.h"
#import "krw_api_internal.h"

#import <sys/sysctl.h>

// The current Terminus engine resolves targets from the exact kernelcache and
// live ANE, but its public API only exposes slide/base. Samae also needs the
// process and sandbox offsets for issuing its file-access tokens. Keep the
// existing KPF helper for that narrow purpose.
static NSLock *LayoutLock(void) {
    static NSLock *lock;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        lock = [NSLock new];
        lock.name = @"Samae.TerminusLayout";
    });
    return lock;
}

static NSString *SysctlString(const char *name) {
    size_t size = 0;
    if (sysctlbyname(name, NULL, &size, NULL, 0) != 0 || size == 0) return nil;
    NSMutableData *data = [NSMutableData dataWithLength:size];
    if (sysctlbyname(name, data.mutableBytes, &size, NULL, 0) != 0) return nil;
    const uint8_t *bytes = data.bytes;
    while (size && bytes[size - 1] == 0) --size;
    return [[NSString alloc] initWithBytes:bytes length:size
                                  encoding:NSUTF8StringEncoding];
}

static NSURL *KernelcacheDirectory(void) {
    NSURL *caches = [[NSFileManager defaultManager]
        URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *directory = [caches URLByAppendingPathComponent:@"Kernelcaches"
                                               isDirectory:YES];
    [[NSFileManager defaultManager] createDirectoryAtURL:directory
                              withIntermediateDirectories:YES
                                               attributes:nil error:nil];
    return directory;
}

static NSString *KernelcachePath(NSString *machine, NSString *build) {
    NSArray<NSString *> *names = @[
        [NSString stringWithFormat:@"kernelcache.%@-%@", machine, build],
        [NSString stringWithFormat:@"kernelcache.%@-%@",
            machine.lowercaseString, build],
        @"kernelcache",
    ];
    for (NSString *name in names) {
        NSString *path = [NSBundle.mainBundle pathForResource:name ofType:nil];
        if (path.length) return path;
    }
    NSURL *cached = [KernelcacheDirectory()
        URLByAppendingPathComponent:
            [NSString stringWithFormat:@"kernelcache.%@-%@.im4p",
                machine, build]];
    if ([NSFileManager.defaultManager fileExistsAtPath:cached.path]) {
        return cached.path;
    }
    NSString *board = SysctlString("hw.target");
    if (!board.length) return nil;
    NSString *os = [machine.lowercaseString hasPrefix:@"ipad"] ?
        @"iPadOS" : @"iOS";
    if (!grab_kernelcache_for(os, build, machine, board, cached.path)) {
        return nil;
    }
    return [NSFileManager.defaultManager fileExistsAtPath:cached.path] ?
        cached.path : nil;
}

static NSURL *LayoutCacheURL(void) {
    NSURL *caches = [[NSFileManager defaultManager]
        URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    return [caches URLByAppendingPathComponent:@"krw-kpf-cache.plist"];
}

BOOL krw_process_layout(KRWProcessLayout *layout) {
    if (!layout) return NO;
    NSLock *lock = LayoutLock();
    [lock lock];
    @try {
        NSString *machine = SysctlString("hw.machine") ?: @"";
        NSString *build = SysctlString("kern.osversion") ?: @"";
        NSString *path = KernelcachePath(machine, build);
        if (!path.length) return NO;
        NSDictionary<NSString *, id> *attributes =
            [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
        NSString *stamp = [NSString stringWithFormat:@"%@|%@|%llu|%.0f|%zu|v1",
            machine, build, attributes.fileSize,
            attributes.fileModificationDate.timeIntervalSince1970,
            sizeof(KPFResult)];
        NSDictionary<NSString *, id> *cached =
            [NSDictionary dictionaryWithContentsOfURL:LayoutCacheURL()];
        NSData *blob = [cached[@"result"] isKindOfClass:NSData.class] ?
            cached[@"result"] : nil;
        KPFResult result = {0};
        if ([cached[@"stamp"] isEqualToString:stamp] &&
            blob.length == sizeof(KPFResult)) {
            memcpy(&result, blob.bytes, sizeof(KPFResult));
        } else {
            char reason[256] = {0};
            if (kpf_derive_file(path.fileSystemRepresentation, &result,
                               reason, sizeof(reason)) != 0) {
                return NO;
            }
            [@{@"stamp": stamp,
               @"result": [NSData dataWithBytes:&result length:sizeof(result)]}
                writeToURL:LayoutCacheURL() atomically:YES];
        }
        if (!result.allproc || !result.procROOffset ||
            !result.credLabelOffset || !result.labelSandboxOffset) {
            return NO;
        }
        layout->allproc = result.allproc;
        layout->procPidOffset = result.procPidOffset;
        layout->procROOffset = result.procROOffset;
        layout->procROCredOffset = result.procROCredOffset;
        layout->credLabelOffset = result.credLabelOffset;
        layout->labelSandboxOffset = result.labelSandboxOffset;
        return YES;
    } @finally {
        [lock unlock];
    }
}

int krw_kzero64(uint64_t address) {
    NSRecursiveLock *lock = KRWAPILock();
    [lock lock];
    @try {
        KRWContext *context = KRWAPIContext();
        if (!context.primitiveActive) {
            return KRWAPISetError(KRWStatusNotReady,
                @"kzero64 before krw_init");
        }
        if ([context isStableSocketCarrierActive]) {
            uint64_t zero = 0;
            return krw_kwritebuf(address, &zero, sizeof(zero));
        }
        NSError *error = nil;
        if (![context zero64AtAddress:address error:&error]) {
            return KRWAPISetError(KRWStatusPrimitiveFailed,
                [NSString stringWithFormat:@"kzero64 failed: %@",
                    error.localizedDescription ?: context.lastError]);
        }
        KRWAPIClearError();
        return KRWStatusOK;
    } @finally {
        [lock unlock];
    }
}
