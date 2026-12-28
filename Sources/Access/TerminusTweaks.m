// SPDX-License-Identifier: GPL-3.0-only
//
//  TerminusTweaks.m
//  Samae
//
//  SpringBoard RemoteCall and kernel-backed file actions for the Terminus
//  route. The RemoteCall engines are the upstream Terminus demo implementations
//  (legacy 39-bit and Duo 42-bit). A session is opened for each action and the
//  kernel carrier is torn down before returning, except when the RemoteCall
//  engine reports that tearing down would be unsafe.

#import "TerminusTweaks.h"

#import "RemoteCall/bulk_session_lease.h"
#import "RemoteCall/demo_target.h"
#import "RemoteCall/rc_compat.h"
#import "RemoteCall/remote_actions.h"
#import "RemoteCall/remotecall.h"
#import "RemoteCall/remotecall/duo_milestone.h"
#import "RemoteCall/remotecall/duo_worker_io.h"
#import "krw.h"
#import "krw_private.h"

#import <fcntl.h>
#import <mach/mach.h>
#import <errno.h>
#import <string.h>
#import <sys/mman.h>
#import <sys/stat.h>
#import <unistd.h>

// The RemoteCall demo uses this exact file-table layout on the iOS 26/27 XNU
// family. The ownership validation below compares the resolved fsnode uid/gid
// with fstat() before writing anything, so a layout mismatch fails closed.
static const uint32_t kProcFdCandidateOffsets[] = { 0xd0, 0xd8, 0xc8 };
static const uint32_t kFileDescOfilesOffset = 0x28;
static const uint32_t kFileProcGlobOffset = 0x10;
static const uint32_t kFileGlobDataOffset = 0x38;
static const uint32_t kVnodeDataOffset = 0xe0;
static const uint32_t kAPFSFsnodeOwnerOffset = 0x80;
static const uint32_t kTaskMapOffset = 0x28;
static const uint64_t kVMProtRead = 0x1;
static const uint64_t kVMProtWrite = 0x2;
static const uint64_t kVMFaultProtMask = 0x780ULL;
static const uint64_t kVMFaultMaxProtMask = 0x7800ULL;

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

static krw_log_block_t TweakLogger(void) {
    return ^(NSString *line) {
        NSLog(@"[TerminusTweaks] %@", line);
    };
}

static BOOL BeginSession(NSString **error) {
    if (gKernelSessionPoisoned) {
        SetError(error, @"A previous Terminus action left unsafe state. Reboot before trying again.");
        return NO;
    }
    [TweakLock() lock];
    int status = krw_init(TweakLogger());
    if (status != KRWStatusOK) {
        NSString *message = [NSString stringWithFormat:
            @"Terminus could not start a kernel session: %@",
            krw_last_error() ?: @"unknown error"];
        [TweakLock() unlock];
        SetError(error, message);
        return NO;
    }
    return YES;
}

static BOOL EndSession(BOOL unsafe, NSString **error) {
    BOOL clean = YES;
    if (unsafe) {
        gKernelSessionPoisoned = YES;
        clean = NO;
        NSLog(@"[TerminusTweaks] remote call retained unsafe state; reboot required");
    } else {
        int status = krw_deinit();
        if (status != KRWStatusOK) {
            gKernelSessionPoisoned = YES;
            clean = NO;
            NSString *message = [NSString stringWithFormat:
                @"Terminus kernel cleanup failed: %@",
                krw_last_error() ?: @"unknown error"];
            if (error) *error = message;
        }
    }
    [TweakLock() unlock];
    return clean;
}

static BOOL ResolveRuntime(NSString **error) {
    NSString *detail = nil;
    if (!RCDemoResolveTarget(&detail)) {
        SetError(error, detail ?: @"Terminus's live layout could not be resolved");
        return NO;
    }
    return YES;
}

static BOOL CanonicalPointer(uint64_t raw, uint32_t bits, uint64_t *out) {
    if (bits != 39 && bits != 42) return NO;
    uint64_t mask = (UINT64_C(1) << bits) - 1;
    uint64_t canonical = raw & mask;
    if (canonical & (UINT64_C(1) << (bits - 1))) canonical |= ~mask;
    if (!canonical) return NO;
    uint64_t top = canonical >> 32;
    BOOL range = bits == 39
        ? top >= UINT64_C(0xffffffc0) && top <= UINT64_C(0xfffffff0)
        : top >= UINT64_C(0xfffffc00) && top <= UINT64_C(0xfffffeff);
    if (!range) return NO;
    const uint64_t tagMask = UINT64_C(0x0f00000000000000);
    *out = bits == 42
        ? (canonical & ~tagMask) | (raw & tagMask)
        : canonical;
    return YES;
}

static BOOL ReadPointer(uint64_t address, uint32_t bits, uint64_t *out) {
    uint64_t raw = 0;
    if (krw_kreadbuf(address, &raw, sizeof(raw)) != KRWStatusOK) return NO;
    return CanonicalPointer(raw, bits, out);
}

static BOOL Read32(uint64_t address, uint32_t *out) {
    uint32_t value = 0;
    if (krw_kreadbuf(address, &value, sizeof(value)) != KRWStatusOK) return NO;
    *out = value;
    return YES;
}

static BOOL Read64(uint64_t address, uint64_t *out) {
    uint64_t value = 0;
    if (krw_kreadbuf(address, &value, sizeof(value)) != KRWStatusOK) return NO;
    *out = value;
    return YES;
}

static BOOL Write64(uint64_t address, uint64_t value) {
    return krw_kwritebuf(address, &value, sizeof(value)) == KRWStatusOK;
}

static BOOL Write32(uint64_t address, uint32_t value) {
    return krw_kwritebuf(address, &value, sizeof(value)) == KRWStatusOK;
}

static BOOL RunLegacyAction(RCSBAction action, NSInteger count,
                            NSString **error, BOOL *unsafe) {
    if (!rc_compat_init()) {
        SetError(error, @"Terminus's RemoteCall layout is unavailable");
        return NO;
    }
    NSString *detail = nil;
    if (!RCBulkSessionAdmit(&detail)) {
        SetError(error, detail ?: @"A previous bulk session did not close");
        return NO;
    }
    if (!RCBulkSessionBegin(&detail)) {
        SetError(error, detail ?: @"Could not open the RemoteCall bulk session");
        return NO;
    }
    int result = rc_legacy_perform(action, count, TweakLogger(), &detail);
    NSString *endDetail = nil;
    BOOL sessionUnsafe = rc_session_unsafe();
    BOOL ended = sessionUnsafe ? NO : RCBulkSessionEnd(&endDetail);
    if (sessionUnsafe) *unsafe = YES;
    if (result != 0) {
        SetError(error, detail ?: @"SpringBoard RemoteCall failed");
        return NO;
    }
    if (!ended) {
        if (sessionUnsafe) {
            SetError(error, detail.length ? detail :
                @"SpringBoard RemoteCall left unsafe state; reboot required");
        } else {
            SetError(error, endDetail ?: @"Could not close the RemoteCall bulk session");
        }
        return NO;
    }
    return YES;
}

static BOOL RunDuoAction(RCSBAction action, NSInteger count,
                         NSString **error, BOOL *unsafe) {
    RCDuoWorkerIOPrepareLocalToken();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        RCDuoWorkerIOServer();
    });

    RCDuoWorkerIO io = { .fd = -1 };
    NSError *operationError = nil;
    BOOL connected = RCDuoWorkerIOConnect(&io, NULL, &operationError);
    BOOL attached = connected &&
        krw_duo_attach_worker_io(&io, &operationError);
    BOOL passed = NO;
    NSString *detail = nil;
    if (attached) {
        passed = rc_duo_perform(action, count, TweakLogger(), &detail) == 0;
        krw_duo_detach_worker_io();
    }
    if (io.fd >= 0 && !krw_duo_worker_io_quarantined()) {
        RCDuoWorkerIOQuiesce(&io, NULL);
        RCDuoWorkerIOClose(&io);
    }
    if (krw_duo_worker_io_quarantined()) *unsafe = YES;
    if (!passed) {
        SetError(error, detail.length ? detail :
            (operationError.localizedDescription ?: @"SpringBoard RemoteCall failed"));
    }
    return passed;
}

static BOOL RunSpringBoardAction(RCSBAction action, NSInteger count,
                                 NSString **error) {
    BOOL succeeded = NO;
    BOOL unsafe = NO;
    if (!BeginSession(error)) return NO;
    if (!ResolveRuntime(error)) {
        EndSession(NO, error);
        return NO;
    }
    if (RCDemoCurrentTarget() == RCDemoTargetDuo) {
        succeeded = RunDuoAction(action, count, error, &unsafe);
    } else {
        succeeded = RunLegacyAction(action, count, error, &unsafe);
    }
    BOOL clean = EndSession(unsafe, error);
    return succeeded && clean;
}

BOOL SamaeTerminusSetDockIcons(NSInteger count, NSString **error) {
    // The 5 App Dock tool asks for five; accept the same range as Lara's
    // RemoteCall customizer so the bridge stays generally useful.
    if (count < 1) count = 1;
    if (count > 50) count = 50;
    return RunSpringBoardAction(RCSBActionDock, count, error);
}

BOOL SamaeTerminusHideIconLabels(NSString **error) {
    return RunSpringBoardAction(RCSBActionHideLabels, 0, error);
}

static BOOL FindVMMapEntry(uint64_t selfTask, uint32_t bits,
                           uint64_t userAddress, uint64_t *entryOut,
                           NSString **error) {
    uint64_t map = 0;
    if (!ReadPointer(selfTask + kTaskMapOffset, bits, &map)) {
        SetError(error, @"Could not resolve the current task's VM map");
        return NO;
    }
    uint64_t header = map + 0x10;
    uint64_t entry = 0;
    uint32_t count = 0;
    if (!ReadPointer(header + 0x08, bits, &entry) ||
        !Read32(header + 0x20, &count) || count == 0 || count > 100000) {
        SetError(error, @"The current task's VM map is not valid");
        return NO;
    }
    for (uint32_t index = 0; index < count && entry; index++) {
        uint64_t start = 0, end = 0, next = 0;
        if (!Read64(entry + 0x10, &start) ||
            !Read64(entry + 0x18, &end) ||
            !ReadPointer(entry + 0x08, bits, &next)) {
            SetError(error, @"Could not walk the current task's VM map");
            return NO;
        }
        if (userAddress >= start && userAddress < end) {
            *entryOut = entry;
            return YES;
        }
        entry = next;
    }
    SetError(error, @"The file mapping has no VM map entry");
    return NO;
}

BOOL SamaeTerminusOverwriteFile(NSString *path, NSData *data,
                                NSString **error) {
    if (!path.length || !data.length) {
        SetError(error, @"The target path and replacement data are required");
        return NO;
    }
    BOOL succeeded = NO;
    BOOL unsafe = NO;
    if (!BeginSession(error)) return NO;
    if (!ResolveRuntime(error)) {
        EndSession(NO, error);
        return NO;
    }
    const RCDemoLayout *layout = RCDemoCurrentLayout();
    if (!layout || !layout->self_task) {
        SetError(error, @"Terminus did not resolve the current task");
        EndSession(NO, error);
        return NO;
    }

    int fd = open(path.fileSystemRepresentation, O_RDONLY);
    if (fd < 0) {
        SetError(error, [NSString stringWithFormat:@"Could not open %@: %s",
            path, strerror(errno)]);
        EndSession(NO, error);
        return NO;
    }
    off_t targetSize = lseek(fd, 0, SEEK_END);
    if (targetSize <= 0 || (uint64_t)targetSize < (uint64_t)data.length) {
        SetError(error, [NSString stringWithFormat:
            @"%@ is not large enough for the replacement font",
            path.lastPathComponent]);
        close(fd);
        EndSession(NO, error);
        return NO;
    }
    void *mapped = mmap(NULL, (size_t)targetSize, PROT_READ, MAP_SHARED, fd, 0);
    if (mapped == MAP_FAILED) {
        SetError(error, [NSString stringWithFormat:@"Could not map %@: %s",
            path, strerror(errno)]);
        close(fd);
        EndSession(NO, error);
        return NO;
    }

    uint64_t entry = 0;
    if (!FindVMMapEntry(layout->self_task, layout->kernel_va_bits,
                        (uint64_t)(uintptr_t)mapped, &entry, error)) {
        munmap(mapped, (size_t)targetSize);
        close(fd);
        EndSession(NO, error);
        return NO;
    }
    uint64_t flags = 0;
    if (!Read64(entry + 0x48, &flags)) {
        SetError(error, @"Could not read the file mapping's protection");
        munmap(mapped, (size_t)targetSize);
        close(fd);
        EndSession(NO, error);
        return NO;
    }
    uint64_t desired = (flags & ~(kVMFaultProtMask | kVMFaultMaxProtMask)) |
        ((kVMProtRead | kVMProtWrite) << 7) |
        ((kVMProtRead | kVMProtWrite) << 11);
    if (desired != flags) {
        if (!Write64(entry + 0x48, desired)) {
            SetError(error, @"Could not mark the file mapping writable");
            munmap(mapped, (size_t)targetSize);
            close(fd);
            EndSession(NO, error);
            return NO;
        }
        uint64_t readback = 0;
        if (!Read64(entry + 0x48, &readback) || readback != desired) {
            SetError(error, @"The file mapping protection did not stick");
            munmap(mapped, (size_t)targetSize);
            close(fd);
            EndSession(NO, error);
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
        SetError(error, @"The font write did not read back correctly");
    } else {
        succeeded = YES;
    }
    succeeded = EndSession(unsafe, error) && succeeded;
    return succeeded;
}

static BOOL ResolveFileVnode(uint64_t selfProc, int fd, uint32_t bits,
                             uint64_t *fsnodeOut, struct stat *statusOut) {
    struct stat status;
    if (fstat(fd, &status) != 0) return NO;
    for (size_t index = 0;
         index < sizeof(kProcFdCandidateOffsets) / sizeof(kProcFdCandidateOffsets[0]);
         index++) {
        uint64_t filedesc = 0, ofiles = 0, fileproc = 0;
        uint64_t fileglob = 0, vnode = 0, fsnode = 0;
        if (!ReadPointer(selfProc + kProcFdCandidateOffsets[index], bits,
                         &filedesc) ||
            !ReadPointer(filedesc + kFileDescOfilesOffset, bits, &ofiles) ||
            !ReadPointer(ofiles + sizeof(uint64_t) * (uint64_t)fd, bits,
                         &fileproc) ||
            !ReadPointer(fileproc + kFileProcGlobOffset, bits, &fileglob) ||
            !ReadPointer(fileglob + kFileGlobDataOffset, bits, &vnode) ||
            !ReadPointer(vnode + kVnodeDataOffset, bits, &fsnode)) {
            continue;
        }
        uint32_t uid = 0, gid = 0;
        if (!Read32(fsnode + kAPFSFsnodeOwnerOffset, &uid) ||
            !Read32(fsnode + kAPFSFsnodeOwnerOffset + 4, &gid)) {
            continue;
        }
        if (uid != (uint32_t)status.st_uid ||
            gid != (uint32_t)status.st_gid) {
            continue;
        }
        *fsnodeOut = fsnode;
        *statusOut = status;
        return YES;
    }
    return NO;
}

BOOL SamaeTerminusSetFileOwner(NSString *path, uid_t uid, gid_t gid,
                               NSString **error) {
    if (!path.length) {
        SetError(error, @"A path is required");
        return NO;
    }
    BOOL succeeded = NO;
    BOOL unsafe = NO;
    if (!BeginSession(error)) return NO;
    if (!ResolveRuntime(error)) {
        EndSession(NO, error);
        return NO;
    }
    const RCDemoLayout *layout = RCDemoCurrentLayout();
    if (!layout || !layout->self_proc) {
        SetError(error, @"Terminus did not resolve the current process");
        EndSession(NO, error);
        return NO;
    }

    int fd = open(path.fileSystemRepresentation, O_RDONLY);
    if (fd < 0) {
        SetError(error, [NSString stringWithFormat:@"Could not open %@: %s",
            path, strerror(errno)]);
        EndSession(NO, error);
        return NO;
    }
    uint64_t fsnode = 0;
    struct stat status;
    if (!ResolveFileVnode(layout->self_proc, fd, layout->kernel_va_bits,
                          &fsnode, &status)) {
        SetError(error, @"Could not resolve the file's ownership record");
        close(fd);
        EndSession(NO, error);
        return NO;
    }
    uint64_t owners = ((uint64_t)gid << 32) | (uint64_t)uid;
    if (!Write64(fsnode + kAPFSFsnodeOwnerOffset, owners)) {
        SetError(error, @"Could not update the file ownership record");
        close(fd);
        EndSession(NO, error);
        return NO;
    }
    uint64_t readback = 0;
    if (!Read64(fsnode + kAPFSFsnodeOwnerOffset, &readback) ||
        readback != owners) {
        SetError(error, @"The ownership change did not stick");
        close(fd);
        EndSession(NO, error);
        return NO;
    }
    sync();
    struct stat after;
    if (fstat(fd, &after) == 0 &&
        (uint32_t)after.st_uid == (uint32_t)uid &&
        (uint32_t)after.st_gid == (uint32_t)gid) {
        succeeded = YES;
    } else {
        SetError(error, @"The ownership change was not visible to the filesystem");
    }
    close(fd);
    succeeded = EndSession(unsafe, error) && succeeded;
    return succeeded;
}
