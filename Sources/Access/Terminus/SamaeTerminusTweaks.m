// SPDX-License-Identifier: GPL-3.0-only
//
//  SamaeTerminusTweaks.m
//  Samae
//
//  Terminus-only actions on Terminus's Terminus engine. SpringBoard actions
//  use Terminus's Duo general session on current targets (legacy RemoteCall on
//  the A13 route), releasing the session after the action so SpringBoard's main
//  thread is not left held. Files use Terminus's APFS helpers.

#import "SamaeTerminusTweaks.h"
#import "SamaeTerminusBridge.h"

#import "Kernel/terminus_backend.h"
#import "Kernel/terminus_a13_legacy.h"
#import "Kernel/terminus_duo_selftest.h"
#import "Kernel/offsets.h"
#import "Kernel/kutils.h"
#import "Kernel/terminus_sbx.h"
#import "Kernel/kexploit_opa334.h"
#import "TaskRop/VM.h"
#import "Tweaks/SamaeTerminusRemoteCallShim.h"
#import "Tweaks/SamaeTerminusSpringBoardActions.h"
#import "Tweaks/SamaeTerminusSBCustomizer.h"
#import "Tweaks/SamaeTerminusAppSwitcherGrid.h"
#import "Tweaks/SamaeTerminusIPadDock.h"
#import "Tweaks/SamaeTerminusLockedPreviews.h"
#import "Tweaks/SamaeTerminusStatBar.h"
#import "Tweaks/SamaeTerminusNSBar.h"
#import "Tweaks/SamaeTerminusHideHomeBar.h"
#import "Tweaks/SamaeTerminusNiceBarLite.h"
#import "Tweaks/SamaeTerminusRemoteObjC.h"
#import "Tweaks/SamaeTerminusOneShotTweaks.h"
#import "Tweaks/SamaeTerminusLayoutExtras.h"
#import "Tweaks/SamaeTerminusDragCoefficient.h"

#import <fcntl.h>
#import <mach/mach.h>
#import <errno.h>
#import <string.h>
#import <sys/mman.h>
#import <sys/stat.h>
#import <unistd.h>

static const uint64_t kEntryFlagsOffset = 0x38;
static const uint32_t kEntryProtMask = 0x70;
static const uint32_t kEntryMaxProtMask = 0xf00;
static const uint32_t kVMProtRead = 0x1;
static const uint32_t kVMProtWrite = 0x2;

static NSRecursiveLock *TweakLock(void) {
    static NSRecursiveLock *lock;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        lock = [NSRecursiveLock new];
        lock.name = @"Samae.TerminusTweaks";
    });
    return lock;
}

static void SetError(NSString **error, NSString *message) {
    if (error) *error = message;
}

static BOOL EnsureBackend(NSString **error) {
    if (!terminus_backend_target_supported()) {
        SetError(error, @"This iOS 27 build does not have a supported Terminus target.");
        return NO;
    }
    // Cached sandbox tokens make file access work after an app relaunch, but
    // they do not authorise a new kernel chain. On A18/M4 only the explicit
    // Run Terminus action (which leaves the backend ready in this process) may
    // start one.
    if (terminus_requires_manual_start() && !terminus_backend_is_ready()) {
        SetError(error, @"A18/M4 requires a manual Terminus start. "
            @"Open Settings → Access → Run Terminus.");
        return NO;
    }
    if (!terminus_warm_kernel_backend()) {
        SetError(error, @"Terminus kernel access is not ready.");
        return NO;
    }
    return YES;
}

static BOOL BeginSession(NSString **error) {
    [TweakLock() lock];
    if (!EnsureBackend(error)) {
        [TweakLock() unlock];
        return NO;
    }
    return YES;
}

// Terminus uses the Duo general session for SpringBoard on current targets.
// The legacy init_remote_call path is kept only for devices where the Duo
// session is unavailable (the A13/39-bit Legacy route).
static BOOL EnsureDuoSpringBoardSession(NSString **error) {
    if (TerminusDuoGeneralSessionActive()) return YES;
    NSString *duoError = nil;
    if (!TerminusDuoGeneralSessionStart(&duoError)) {
        SetError(error, duoError.length
            ? [NSString stringWithFormat:
                @"Terminus could not open a SpringBoard Duo session: %@", duoError]
            : @"Terminus could not open a SpringBoard Duo session.");
        return NO;
    }
    return YES;
}

static RemoteCall *OpenSpringBoardCall(NSString **error) {
    if (terminus_backend_file_tools_only()) {
        SetError(error, @"SpringBoard tweaks are not available on iOS 27 beta "
            @"builds. Terminus still provides file access.");
        return nil;
    }
    if (TerminusDuoRemoteCallSupported()) {
        if (!EnsureDuoSpringBoardSession(error)) return nil;
        return [RemoteCall duoSessionCall];
    }

    RemoteCall *proc = [[RemoteCall alloc] initWithProcess:@"SpringBoard"
                                       useMigFilterBypass:NO];
    if (!proc) {
        const char *reason = remote_call_init_failure_description(
            remote_call_last_init_failure());
        SetError(error, [NSString stringWithFormat:
            @"Terminus could not open a SpringBoard RemoteCall session (%s).",
            reason ?: "unknown"]);
    }
    return proc;
}

static void EndSession(void) {
    [TweakLock() unlock];
}

BOOL SamaeTerminusKernelSessionActive(void) {
    return terminus_backend_is_active() ||
           TerminusDuoGeneralSessionActive() ||
           TerminusA13LegacySessionActive();
}

void SamaeTerminusReleaseKernelSession(void) {
    [TweakLock() lock];
    if (TerminusDuoGeneralSessionActive()) {
        TerminusDuoGeneralSessionStop();
    }
    if (TerminusA13LegacySessionActive()) {
        TerminusA13LegacySessionStop();
    }
    if (terminus_backend_is_active()) {
        // The full Terminus cleanup restores the Terminus socket queue and
        // clears its backend-mode flag. Never leave the socket carrier open
        // for iOS to tear down after the process is killed.
        (void)kexploit_terminal_cleanup();
        if (terminus_backend_is_active()) {
            (void)terminus_backend_shutdown();
        }
        kutils_reset_self_cache();
    }
    [TweakLock() unlock];
}

static BOOL RunSpringBoardAction(BOOL hideLabels, NSInteger count,
                                 NSString **error) {
    if (TerminusDuoRemoteCallSupported() && TerminusDuoSessionUsedUp()) {
        SetError(error, @"Reopen Samae to run another SpringBoard tweak. "
            @"Terminus releases its SpringBoard session after each action.");
        return NO;
    }
    if (!BeginSession(error)) return NO;

    RemoteCall *proc = OpenSpringBoardCall(error);
    if (!proc) {
        EndSession();
        return NO;
    }

    int result = hideLabels ? SamaeTerminusSpringBoardHideIconLabels(proc)
                            : SamaeTerminusSpringBoardSetDockIconCount(proc, (int)count);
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
    if (TerminusDuoRemoteCallSupported() && TerminusDuoSessionUsedUp()) {
        SetError(error, @"Reopen Samae to run another SpringBoard tweak. "
            @"Terminus releases its SpringBoard session after each action.");
        return NO;
    }
    if (!BeginSession(error)) return NO;

    RemoteCall *proc = OpenSpringBoardCall(error);
    if (!proc) {
        EndSession();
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
    return SamaeTerminusSetStatusBarTimeFormatLive(format, NO, error);
}

BOOL SamaeTerminusSetStatusBarTimeFormatLive(NSString *format, BOOL liveSeconds,
                                             NSString **error) {
    if (!format.length) {
        SetError(error, @"A date format is required.");
        return NO;
    }
    NSString *value = [format copy];
    return RunSpringBoardHandler(^int(RemoteCall *proc) {
        return SamaeTerminusSpringBoardStatusBarTimeFormat(proc, value.UTF8String,
            liveSeconds) ? 0 : -2;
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
        applied = SamaeTerminusSpringBoardPatchHomeScreenGrid(proc, (int)columns, (int)rows);
        return applied ? 0 : -1;
    }, error);
    return ran && applied;
}

BOOL SamaeTerminusEnableUpsideDown(NSString **error) {
    return RunSpringBoardHandler(^int(RemoteCall *proc) {
        return SamaeTerminusSpringBoardEnableUpsideDown(proc);
    }, error);
}

BOOL SamaeTerminusEnableDebugOverlay(NSString **error) {
    return RunSpringBoardHandler(^int(RemoteCall *proc) {
        return SamaeTerminusSpringBoardEnableDebugOverlay(proc);
    }, error);
}

NSInteger SamaeTerminusGetPerformanceHUD(NSString **error) {
    __block NSInteger value = -1;
    BOOL ran = RunSpringBoardHandler(^int(RemoteCall *proc) {
        value = SamaeTerminusSpringBoardGetPerformanceHUD(proc);
        return 0;
    }, error);
    return ran ? value : -1;
}

BOOL SamaeTerminusSetPerformanceHUD(NSInteger selection, NSString **error) {
    return RunSpringBoardHandler(^int(RemoteCall *proc) {
        return SamaeTerminusSpringBoardSetPerformanceHUD(proc, (int)selection);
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

    uint64_t selfProc = proc_self();
    uint64_t selfTask = selfProc ? proc_task(selfProc) : 0;
    uint64_t vmMap = selfTask ? task_get_vm_map(selfTask) : 0;
    __block uint64_t entry = 0;
    if (vmMap) {
        vm_map_iterate_entries(vmMap, ^(uint64_t start, uint64_t end,
                                        uint64_t candidate, BOOL *stop) {
            if ((uint64_t)(uintptr_t)mapped >= start &&
                (uint64_t)(uintptr_t)mapped < end) {
                entry = candidate;
                *stop = YES;
            }
        });
    }
    if (!entry) {
        SetError(error, @"Could not resolve the file mapping's VM map entry");
        munmap(mapped, (size_t)targetSize);
        close(fd);
        EndSession();
        return NO;
    }

    uint32_t flags = 0;
    if (terminus_backend_read(entry + kEntryFlagsOffset, &flags, sizeof(flags)) != 0) {
        SetError(error, @"Could not read the file mapping's protection");
        munmap(mapped, (size_t)targetSize);
        close(fd);
        EndSession();
        return NO;
    }
    uint32_t desired = (flags & ~(kEntryProtMask | kEntryMaxProtMask)) |
        (((kVMProtRead | kVMProtWrite) & 0x7) << 4) |
        (((kVMProtRead | kVMProtWrite) & 0xf) << 8);
    if (desired != flags) {
        if (terminus_backend_write(entry + kEntryFlagsOffset, &desired,
                                   sizeof(desired)) != 0) {
            SetError(error, @"Could not mark the file mapping writable");
            munmap(mapped, (size_t)targetSize);
            close(fd);
            EndSession();
            return NO;
        }
        uint32_t readback = 0;
        if (terminus_backend_read(entry + kEntryFlagsOffset, &readback,
                                  sizeof(readback)) != 0 ||
            readback != desired) {
            SetError(error, @"The file mapping protection did not stick");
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
    int result = terminus_apfs_chown(path.fileSystemRepresentation, uid, gid);
    EndSession();
    if (result != 0) {
        SetError(error, @"Could not update the file's ownership record");
        return NO;
    }
    return YES;
}

BOOL SamaeTerminusGrantPath(NSString *path, NSString **error) {
    if (!path.length) {
        SetError(error, @"A path is required.");
        return NO;
    }
    return terminus_sbx_grant_path(path.fileSystemRepresentation, error);
}

BOOL SamaeTerminusSetFileMode(NSString *path, mode_t mode, NSString **error) {
    if (!path.length) {
        SetError(error, @"A path is required.");
        return NO;
    }
    if (!BeginSession(error)) return NO;
    int result = terminus_apfs_chmod(path.fileSystemRepresentation, mode);
    EndSession();
    if (result != 0) {
        SetError(error, @"Could not update the file's mode record");
        return NO;
    }
    return YES;
}

// MARK: - Terminus SpringBoard tweaks

static BOOL RunSpringBoardSession(BOOL (^work)(void), NSString **error) {
    if (terminus_backend_file_tools_only()) {
        SetError(error, @"SpringBoard tweaks are not available on iOS 27 beta "
            @"builds. Terminus still provides file access.");
        return NO;
    }
    if (!BeginSession(error)) return NO;
    if (TerminusDuoRemoteCallSupported()) {
        if (!EnsureDuoSpringBoardSession(error)) {
            EndSession();
            return NO;
        }
        BOOL ok = work();
        TerminusDuoGeneralSessionStop();
        EndSession();
        if (!ok) SetError(error, @"SpringBoard did not accept the tweak.");
        return ok;
    }
    RemoteCallSession *session = [[RemoteCallSession alloc]
        initWithProcess:@"SpringBoard" useMigFilterBypass:NO];
    if (!session) {
        EndSession();
        const char *reason = remote_call_init_failure_description(
            remote_call_last_init_failure());
        SetError(error, [NSString stringWithFormat:
            @"Terminus could not open a SpringBoard RemoteCall session (%s).",
            reason ?: "unknown"]);
        return NO;
    }
    __block BOOL ok = NO;
    remote_call_with_session(session, ^{
        ok = work();
    });
    (void)[session destroyRemoteCall];
    EndSession();
    if (!ok) SetError(error, @"SpringBoard did not accept the tweak.");
    return ok;
}

BOOL SamaeTerminusApplySBCustomizer(
    NSInteger dockIcons, NSInteger columns, NSInteger rows, BOOL hideLabels,
    BOOL arrangePages, NSInteger firstPageIcons, NSInteger otherPageIcons,
    BOOL autoDockApp, NSString *dockAppBundleID, NSString **error) {
    NSString *bundleID = [dockAppBundleID copy];
    return RunSpringBoardSession(^BOOL {
        return SamaeTerminusSBCustomizerApplyInSession((int)dockIcons, (int)columns,
            (int)rows, 0, 0, hideLabels, arrangePages, (int)firstPageIcons,
            (int)otherPageIcons, autoDockApp, bundleID.UTF8String);
    }, error);
}

BOOL SamaeTerminusApplyAppSwitcherGrid(BOOL enable, NSString **error) {
    return RunSpringBoardSession(^BOOL {
        return enable ? SamaeTerminusAppSwitcherGridApplyInSession()
                      : SamaeTerminusAppSwitcherGridStopInSession();
    }, error);
}

BOOL SamaeTerminusApplyFloatingDock(BOOL enable, NSString **error) {
    return RunSpringBoardSession(^BOOL {
        return enable ? SamaeTerminusIPadDockApplyInSession()
                      : SamaeTerminusIPadDockStopInSession();
    }, error);
}

BOOL SamaeTerminusApplyLockedPreviews(BOOL enable, NSString **error) {
    return RunSpringBoardSession(^BOOL {
        return enable ? SamaeTerminusLockedPreviewsApplyInSession()
                      : SamaeTerminusLockedPreviewsStopInSession();
    }, error);
}

BOOL SamaeTerminusApplyStatBar(BOOL celsius, BOOL showNetwork, BOOL showCPU,
                               BOOL showLabels, BOOL networkOnly,
                               NSString **error) {
    return RunSpringBoardSession(^BOOL {
        return SamaeTerminusStatBarApplyInSession(celsius, showNetwork, showCPU,
                                        showLabels, networkOnly);
    }, error);
}

BOOL SamaeTerminusStopStatBar(NSString **error) {
    return RunSpringBoardSession(^BOOL {
        return SamaeTerminusStatBarStopInSession();
    }, error);
}

BOOL SamaeTerminusApplyNSBar(NSInteger position, NSString **error) {
    NSBarPosition pos = NSBarPositionTopLeft;
    switch (position) {
        case 1: pos = NSBarPositionBottomLeft; break;
        case 2: pos = NSBarPositionTopRight; break;
        case 3: pos = NSBarPositionBottomRight; break;
        case 4: pos = NSBarPositionCenter; break;
        default: break;
    }
    return RunSpringBoardSession(^BOOL {
        return SamaeTerminusNSBarApplyInSession(pos);
    }, error);
}

BOOL SamaeTerminusStopNSBar(NSString **error) {
    return RunSpringBoardSession(^BOOL {
        return SamaeTerminusNSBarStopInSession();
    }, error);
}

BOOL SamaeTerminusApplyHideHomeBar(BOOL enable, NSString **error) {
    if (!BeginSession(error)) return NO;
    BOOL ok = enable ? SamaeTerminusHideHomeBarApply() : SamaeTerminusHideHomeBarRestore();
    EndSession();
    if (!ok) {
        SetError(error, enable ? @"The Home Bar asset page could not be changed."
                               : @"The Home Bar restore could not be prepared.");
        return NO;
    }
    return YES;
}

BOOL SamaeTerminusApplyNiceBarLiteDefault(NSString **error) {
    NiceBarLiteConfig cfg;
    memset(&cfg, 0, sizeof(cfg));
    cfg.celsius = true;
    cfg.updateMask = UINT32_MAX;
    for (int i = 0; i < NiceBarLiteSlotCount; i++) {
        cfg.slots[i].customText = "";
        cfg.slots[i].timeFormat = "HH:mm";
        cfg.slots[i].weatherText = "Weather --";
        cfg.slots[i].systemLanguage = "en";
    }
    cfg.slots[NiceBarLiteSlotTopLeft].kind = NiceBarLiteContentTimeFormat;
    cfg.slots[NiceBarLiteSlotTopRight].kind = NiceBarLiteContentSystem;
    cfg.slots[NiceBarLiteSlotTopRight].systemItem = NiceBarLiteSystemBatteryPercent;
    cfg.slots[NiceBarLiteSlotBottomLeft].kind = NiceBarLiteContentSystem;
    cfg.slots[NiceBarLiteSlotBottomLeft].systemItem = NiceBarLiteSystemFreeRAM;
    return RunSpringBoardSession(^BOOL {
        return SamaeTerminusNiceBarLiteApplyInSession(cfg);
    }, error);
}

BOOL SamaeTerminusStopNiceBarLite(NSString **error) {
    return RunSpringBoardSession(^BOOL {
        return SamaeTerminusNiceBarLiteStopInSession();
    }, error);
}

static int JITPIDForBundleString(uint64_t bundleString) {
    uint64_t predicateClass = r_class("RBSProcessPredicate");
    uint64_t handleClass = r_class("RBSProcessHandle");
    if (!r_is_objc_ptr(predicateClass) || !r_is_objc_ptr(handleClass)) return 0;
    uint64_t predicate = r_msg2(predicateClass,
        "predicateMatchingBundleIdentifier:", bundleString, 0, 0, 0);
    if (!r_is_objc_ptr(predicate)) return 0;
    uint64_t handle = r_msg2(handleClass, "handleForPredicate:error:",
                             predicate, 0, 0, 0);
    if (!r_is_objc_ptr(handle)) return 0;
    return (int)(r_msg2(handle, "rbs_pid", 0, 0, 0, 0) & 0xffffffffULL);
}

BOOL SamaeTerminusEnableJIT(NSString *bundleID, NSString **error) {
    if (!bundleID.length) {
        SetError(error, @"Choose an app to enable JIT for.");
        return NO;
    }
    NSString *identifier = [bundleID copy];
    __block int status = 0;
    BOOL ran = RunSpringBoardSession(^BOOL {
        uint64_t bundleString = r_cfstr(identifier.UTF8String);
        if (!bundleString) { status = ENOMEM; return NO; }
        int pid = JITPIDForBundleString(bundleString);
        uint64_t workspaceClass = r_class("LSApplicationWorkspace");
        uint64_t workspace = r_is_objc_ptr(workspaceClass)
            ? r_msg2(workspaceClass, "defaultWorkspace", 0, 0, 0, 0) : 0;
        if (pid <= 0) {
            if (!r_is_objc_ptr(workspace)) { status = ESRCH; return NO; }
            r_msg2_main(workspace, "openApplicationWithBundleID:",
                        bundleString, 0, 0, 0);
            for (int i = 0; i < 25 && pid <= 0; i++) {
                usleep(200000);
                pid = JITPIDForBundleString(bundleString);
            }
            if (pid <= 0) { status = ESRCH; return NO; }
        }
        if (pid == getpid()) { status = EPERM; return NO; }
        int rc = (int)r_dlsym_call(R_TIMEOUT, "ptrace", 14 /* PT_ATTACHEXC */,
                                   (uint64_t)pid, 0, 0, 0, 0, 0, 0);
        if (rc == -1 || !r_last_call_ok()) { status = EPERM; return NO; }
        usleep(100000);
        rc = (int)r_dlsym_call(R_TIMEOUT, "ptrace", 11 /* PT_DETACH */,
                               (uint64_t)pid, 0, 0, 0, 0, 0, 0);
        if (rc == -1 || !r_last_call_ok()) { status = EIO; return NO; }
        if (r_is_objc_ptr(workspace)) {
            r_msg2_main(workspace, "openApplicationWithBundleID:",
                        bundleString, 0, 0, 0);
        }
        return YES;
    }, error);
    if (!ran) {
        if (status != 0 && error) {
            SetError(error, [NSString stringWithFormat:
                @"JIT could not be enabled (error %d). The app must be signed with get-task-allow.", status]);
        }
    }
    return ran;
}

// MARK: - One-shot SpringBoard tweaks

typedef bool (*SamaeTerminusTweakApplyFunction)(void);

BOOL SamaeTerminusApplyOneShotTweaks(
    BOOL disableAppLibrary, BOOL disableIconFlyIn, BOOL hideNewAppDots,
    BOOL zeroWakeAnimation, BOOL zeroBacklightFade, BOOL doubleTapToLock,
    BOOL hideDockBackground, BOOL hidePageDots,
    BOOL dragCoefficientEnabled, double dragCoefficient,
    NSString **error) {
    if (dragCoefficient < 0.01) dragCoefficient = 0.01;
    if (dragCoefficient > 2.0) dragCoefficient = 2.0;
    static const struct {
        SamaeTerminusTweak tweak;
        SamaeTerminusTweakApplyFunction apply;
    } tweaks[] = {
        { SamaeTerminusTweakAppLibrary,    SamaeTerminusTweakDisableAppLibraryInSession },
        { SamaeTerminusTweakIconFlyIn,     SamaeTerminusTweakDisableIconFlyInInSession },
        { SamaeTerminusTweakNewAppDots,    SamaeTerminusTweakHideNewAppDotsInSession },
        { SamaeTerminusTweakWakeAnimation, SamaeTerminusTweakZeroWakeAnimationInSession },
        { SamaeTerminusTweakBacklightFade, SamaeTerminusTweakZeroBacklightFadeInSession },
        { SamaeTerminusTweakDoubleTapLock, SamaeTerminusTweakDoubleTapToLockInSession },
        { SamaeTerminusTweakDockBackground, SamaeTerminusTweakHideDockBackgroundInSession },
        { SamaeTerminusTweakPageDots,      SamaeTerminusTweakHidePageDotsInSession },
    };
    // Blocks cannot capture C arrays, so keep the selection in a scalar mask.
    uint32_t selectionMask =
        (disableAppLibrary ? (1u << 0) : 0u) |
        (disableIconFlyIn ? (1u << 1) : 0u) |
        (hideNewAppDots ? (1u << 2) : 0u) |
        (zeroWakeAnimation ? (1u << 3) : 0u) |
        (zeroBacklightFade ? (1u << 4) : 0u) |
        (doubleTapToLock ? (1u << 5) : 0u) |
        (hideDockBackground ? (1u << 6) : 0u) |
        (hidePageDots ? (1u << 7) : 0u);
    return RunSpringBoardSession(^BOOL {
        BOOL ok = YES;
        for (NSUInteger i = 0; i < sizeof(tweaks) / sizeof(tweaks[0]); i++) {
            if (selectionMask & (1u << i)) {
                if (!tweaks[i].apply()) ok = NO;
            } else if (SamaeTerminusTweakUndoPending(tweaks[i].tweak)) {
                if (!SamaeTerminusTweakUndoInSession(tweaks[i].tweak)) ok = NO;
            }
        }
        if (dragCoefficientEnabled) {
            if (!SamaeTerminusDragCoefficientApply(dragCoefficient)) ok = NO;
        } else if (SamaeTerminusTweakUndoPending(SamaeTerminusTweakDragCoefficient)) {
            if (!SamaeTerminusTweakUndoInSession(SamaeTerminusTweakDragCoefficient)) ok = NO;
        }
        return ok;
    }, error);
}

BOOL SamaeTerminusUndoOneShotTweaks(NSString **error) {
    return RunSpringBoardSession(^BOOL {
        BOOL ok = YES;
        for (int i = 0; i < SamaeTerminusTweakCount; i++) {
            SamaeTerminusTweak tweak = (SamaeTerminusTweak)i;
            if (SamaeTerminusTweakUndoPending(tweak) &&
                !SamaeTerminusTweakUndoInSession(tweak)) {
                ok = NO;
            }
        }
        return ok;
    }, error);
}

BOOL SamaeTerminusApplyLayoutExtras(
    double homeExtraLeft, double homeExtraRight,
    double homeExtraTop, double homeExtraBottom,
    double dockExtraLeft, double dockExtraRight,
    double homeScale, double dockScale,
    NSString **error) {
    return RunSpringBoardSession(^BOOL {
        return SamaeTerminusLayoutExtrasApplyInSession(
            homeExtraLeft, homeExtraRight, homeExtraTop, homeExtraBottom,
            dockExtraLeft, dockExtraRight, homeScale, dockScale);
    }, error);
}

BOOL SamaeTerminusRestoreLayoutExtras(NSString **error) {
    return RunSpringBoardSession(^BOOL {
        return SamaeTerminusLayoutExtrasRestoreInSession();
    }, error);
}

void SamaeTerminusPrepareLayoutExtras(void) {
    SamaeTerminusLayoutExtrasPrepareDeviceInfo();
}
