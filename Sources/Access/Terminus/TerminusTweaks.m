// SPDX-License-Identifier: GPL-3.0-only
//
//  TerminusTweaks.m
//  Samae
//
//  Terminus-only actions rebased onto the working Terminus kernel stack:
//  Terminus's signed-profile F2/ANE kernel session, its TaskRop RemoteCall for
//  SpringBoard runtime tweaks, and its current VM-map / APFS helpers for
//  in-place file writes and ownership changes.

#import "TerminusTweaks.h"

#import "TerminusKernel.h"
#import "RemoteCall/RemoteCall.h"
#import "RemoteCall/APFS.h"
#import "RemoteCall/KernelBridge.h"
#import "RemoteCall/SpringBoardActions.h"
#import "RemoteCall/RemoteUtils.h"
#import "RemoteCall/vm.h"
#import "krw.h"
#import "offsets.h"
#import "offsets_profile.h"

#import <fcntl.h>
#import <mach/mach.h>
#import <errno.h>
#import <string.h>
#import <sys/mman.h>
#import <sys/stat.h>
#import <unistd.h>

static const uint64_t kTaskMapOffset = 0x28;
// Terminus's vm_map_entry layout: protection bits 4..6, maxprot bits 8..11.
static const uint64_t kEntryFlagsOffset = 0x38;
static const uint64_t kEntryProtMask = 0x70;
static const uint64_t kEntryMaxProtMask = 0xf00;
static const uint64_t kVMProtRead = 0x1;
static const uint64_t kVMProtWrite = 0x2;

static NSRecursiveLock *TweakLock(void) {
    static NSRecursiveLock *lock;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        lock = [NSRecursiveLock new];
        lock.name = @"Samae.TerminusTweaks";
    });
    return lock;
}

static BOOL gKernelSessionPoisoned = NO;

static void SetError(NSString **error, NSString *message) {
    if (error) *error = message;
}

static BOOL BeginSession(NSString **error) {
    if (gKernelSessionPoisoned) {
        SetError(error, @"A previous Terminus action left unsafe state. Reboot before trying again.");
        return NO;
    }
    [TweakLock() lock];
    NSString *kernelError = nil;
    if (!SamaeTerminusKernelBegin(&kernelError)) {
        [TweakLock() unlock];
        SetError(error, kernelError ?: @"Terminus could not start the kernel session.");
        return NO;
    }
    // TaskRop's utility layer reads these offsets and the kernel base/slide
    // globals. The kernel session is already live at this point.
    init_offsets();
    SamaeTerminusKernelTaskRopSyncGlobals();
    return YES;
}

static void EndSession(void) {
    SamaeTerminusKernelEnd();
    [TweakLock() unlock];
}

static BOOL RunSpringBoardAction(BOOL hideLabels, NSInteger count,
                                 NSString **error) {
    if (!BeginSession(error)) return NO;

    RemoteCall *proc = [[RemoteCall alloc] initWithProcess:@"SpringBoard"
                                       useMigFilterBypass:NO];
    if (!proc) {
        NSString *detail = [RemoteCall lastInitError];
        EndSession();
        SetError(error, detail.length ? detail
            : @"Terminus could not open a SpringBoard RemoteCall session.");
        return NO;
    }

    int result = hideLabels ? hide_icon_labels(proc)
                            : set_dock_icon_count(proc, (int)count);

    // Destroying the session restores SpringBoard's exception state. Terminus's
    // own UI calls destroy without treating a nonzero return as fatal; the
    // kernel carrier is torn down separately below.
    (void)[proc destroyRemoteCall];
    EndSession();

    if (hideLabels) {
        if (result > 0) return YES;
        SetError(error, @"SpringBoard did not accept the Hide Labels change.");
        return NO;
    }
    if (result == 0) return YES;
    SetError(error, @"SpringBoard did not accept the Dock icon count change.");
    return NO;
}

BOOL SamaeTerminusSetDockIcons(NSInteger count, NSString **error) {
    if (count < 1) count = 1;
    if (count > 50) count = 50;
    return RunSpringBoardAction(NO, count, error);
}

BOOL SamaeTerminusHideIconLabels(NSString **error) {
    return RunSpringBoardAction(YES, 0, error);
}

static BOOL RunSpringBoardHandler(int (^handler)(RemoteCall *proc),
                                  NSString **error) {
    if (!BeginSession(error)) return NO;

    RemoteCall *proc = [[RemoteCall alloc] initWithProcess:@"SpringBoard"
                                       useMigFilterBypass:NO];
    if (!proc) {
        NSString *detail = [RemoteCall lastInitError];
        EndSession();
        SetError(error, detail.length ? detail
            : @"Terminus could not open a SpringBoard RemoteCall session.");
        return NO;
    }

    int result = handler(proc);
    (void)[proc destroyRemoteCall];
    EndSession();

    if (result != 0) {
        SetError(error, [NSString stringWithFormat:
            @"SpringBoard did not accept the change (%d).", result]);
        return NO;
    }
    return YES;
}

BOOL SamaeTerminusSetStatusBarTimeFormat(NSString *format, NSString **error) {
    if (!format.length) {
        SetError(error, @"A date format is required.");
        return NO;
    }
    // Keep the format string alive for the synchronous remote call.
    NSString *value = [format copy];
    return RunSpringBoardHandler(^int(RemoteCall *proc) {
        status_bar_time_format(proc, value.UTF8String);
        return 0;
    }, error);
}

BOOL SamaeTerminusSetHomeScreenGrid(NSInteger columns, NSInteger rows,
                                    NSString **error) {
    if (columns < 1 || columns > 10 || rows < 1 || rows > 10) {
        SetError(error, @"Home Screen rows and columns must be between 1 and 10.");
        return NO;
    }
    __block BOOL applied = NO;
    BOOL ran = RunSpringBoardHandler(^int(RemoteCall *proc) {
        applied = patch_homescreen_grid(proc, (int)columns, (int)rows);
        return applied ? 0 : -1;
    }, error);
    return ran && applied;
}

BOOL SamaeTerminusEnableUpsideDown(NSString **error) {
    return RunSpringBoardHandler(^int(RemoteCall *proc) {
        return enable_upside_down(proc);
    }, error);
}

BOOL SamaeTerminusEnableDebugOverlay(NSString **error) {
    return RunSpringBoardHandler(^int(RemoteCall *proc) {
        return enable_debug_overlay(proc);
    }, error);
}

NSInteger SamaeTerminusGetPerformanceHUD(NSString **error) {
    __block NSInteger value = -1;
    BOOL ran = RunSpringBoardHandler(^int(RemoteCall *proc) {
        value = get_performance_hud(proc);
        return 0;
    }, error);
    return ran ? value : -1;
}

BOOL SamaeTerminusSetPerformanceHUD(NSInteger selection, NSString **error) {
    return RunSpringBoardHandler(^int(RemoteCall *proc) {
        return set_performance_hud(proc, (int)selection);
    }, error);
}

BOOL SamaeTerminusOverwriteFile(NSString *path, NSData *data,
                                NSString **error) {
    if (!path.length || !data.length) {
        SetError(error, @"The target path and replacement data are required");
        return NO;
    }
    if (!BeginSession(error)) return NO;

    BOOL succeeded = NO;
    int fd = open(path.fileSystemRepresentation, O_RDONLY);
    if (fd < 0) {
        SetError(error, [NSString stringWithFormat:@"Could not open %@: %s",
            path.lastPathComponent, strerror(errno)]);
        EndSession();
        return NO;
    }
    off_t targetSize = lseek(fd, 0, SEEK_END);
    if (targetSize <= 0 || (uint64_t)targetSize < (uint64_t)data.length) {
        SetError(error, [NSString stringWithFormat:
            @"%@ is not large enough for the replacement data",
            path.lastPathComponent]);
        close(fd);
        EndSession();
        return NO;
    }

    void *mapped = mmap(NULL, (size_t)targetSize, PROT_READ, MAP_SHARED, fd, 0);
    if (mapped == MAP_FAILED) {
        SetError(error, [NSString stringWithFormat:@"Could not map %@: %s",
            path.lastPathComponent, strerror(errno)]);
        close(fd);
        EndSession();
        return NO;
    }

    uint64_t selfProc = ds_get_our_proc();
    uint64_t selfTask = ds_get_our_task();
    if (!selfTask && selfProc) selfTask = proc_task(selfProc);
    if (!selfTask) selfTask = task_self();

    uint64_t vmMap = selfTask ? ds_kreadptr(selfTask + kTaskMapOffset) : 0;
    uint64_t entry = (vmMap && terminus_profile_is_kptr(vmMap))
        ? vmmapfindentry(vmMap, (uint64_t)(uintptr_t)mapped) : 0;
    if (!entry) {
        SetError(error, @"Could not resolve the file mapping's VM map entry");
        munmap(mapped, (size_t)targetSize);
        close(fd);
        EndSession();
        return NO;
    }

    uint64_t flags = ds_kread64(entry + kEntryFlagsOffset);
    uint64_t desired = (flags & ~(kEntryProtMask | kEntryMaxProtMask)) |
        (((kVMProtRead | kVMProtWrite) & 0x7ULL) << 4) |
        (((kVMProtRead | kVMProtWrite) & 0xfULL) << 8);
    if (desired != flags) {
        ds_kwrite64(entry + kEntryFlagsOffset, desired);
        uint64_t readback = ds_kread64(entry + kEntryFlagsOffset);
        if (readback != desired) {
            SetError(error, @"Could not mark the file mapping writable");
            munmap(mapped, (size_t)targetSize);
            close(fd);
            EndSession();
            return NO;
        }
    }

    memcpy(mapped, data.bytes, data.length);
    if ((uint64_t)data.length < (uint64_t)targetSize) {
        memset((uint8_t *)mapped + data.length, 0,
               (size_t)targetSize - data.length);
    }
    munmap(mapped, (size_t)targetSize);
    sync();

    uint8_t *check = malloc(data.length);
    BOOL verified = NO;
    if (check) {
        ssize_t got = pread(fd, check, data.length, 0);
        verified = got == (ssize_t)data.length &&
            memcmp(check, data.bytes, data.length) == 0;
        free(check);
    }
    close(fd);
    if (!verified) {
        SetError(error, @"The file write did not read back correctly");
    } else {
        succeeded = YES;
    }
    EndSession();
    return succeeded;
}

BOOL SamaeTerminusSetFileOwner(NSString *path, uid_t uid, gid_t gid,
                               NSString **error) {
    if (!path.length) {
        SetError(error, @"A path is required");
        return NO;
    }
    if (!BeginSession(error)) return NO;

    int result = apfs_own(path.fileSystemRepresentation, uid, gid);
    EndSession();
    if (result != 0) {
        SetError(error, @"Could not update the file's ownership record");
        return NO;
    }
    return YES;
}
