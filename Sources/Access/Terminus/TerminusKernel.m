// SPDX-License-Identifier: AGPL-3.0-only
//
//  TerminusKernel.m
//  Samae
//
//  Starts the Terminus profile-driven kernel session and issues the same
//  read-write sandbox tokens Samae's older Terminus bridge produced. The
//  extension-walk code is Samae's existing GPL-3.0 token logic adapted to the
//  Terminus profile offsets and libkrw primitives.

#import "TerminusKernel.h"
#import "krw.h"
#import "offsets.h"
#import "offsets_profile.h"
#import "RemoteCall/KernelBridge.h"

#import <dirent.h>
#import <errno.h>
#import <fcntl.h>
#import <limits.h>
#import <mach/mach_time.h>
#import <stdlib.h>
#import <string.h>
#import <sys/stat.h>
#import <unistd.h>

extern char *sandbox_extension_issue_file(const char *extension_class,
                                          const char *path, uint32_t flags);
extern int64_t sandbox_extension_consume(const char *token);
extern int sandbox_extension_release(int64_t handle);

static const char *const kReadWriteClass = "com.apple.app-sandbox.read-write";

static const uint64_t kSandboxExtensionSetOffset = 0x10;
static const unsigned kExtensionBucketCount = 9;
static const uint64_t kClassNodeListOffset = 0x08;
static const uint64_t kExtensionTypeOffset = 0x36;
static const uint64_t kExtensionPathOffset = 0x40;
static const uint64_t kExtensionLengthOffset = 0x48;
static const unsigned kMaximumListLength = 4096;

typedef struct {
    NSString *failure;
    unsigned reads;
} LFTokenWalk;

static BOOL LFFail(LFTokenWalk *walk, NSString *format, ...) NS_FORMAT_FUNCTION(2, 3);
static BOOL LFFail(LFTokenWalk *walk, NSString *format, ...) {
    va_list args;
    va_start(args, format);
    walk->failure = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSLog(@"[Terminus][SBX] FAIL %@", walk->failure);
    return NO;
}

static BOOL LFIsPointer(uint64_t raw) {
    return raw && terminus_profile_is_kptr(raw);
}

static uint64_t LFPreservePointer(uint64_t raw) {
    if (!raw) return 0;
    terminus_profile_note_raw_ptr(raw);
    return terminus_profile_preserve_ptr(raw);
}

static BOOL LFRead(LFTokenWalk *walk, uint64_t address, void *out,
                   size_t size, const char *what) {
    if (!LFIsPointer(address)) {
        return LFFail(walk, @"%s: 0x%llx is not a canonical kernel address",
                      what, address);
    }
    ++walk->reads;
    int result = kread_buf(address, out, size);
    if (result != 0) {
        return LFFail(walk, @"%s: kernel read at 0x%llx failed (%d)",
                      what, address, result);
    }
    return YES;
}

static BOOL LFReadPointer(LFTokenWalk *walk, uint64_t address,
                          uint64_t *out, const char *what) {
    uint64_t raw = 0;
    if (!LFRead(walk, address, &raw, sizeof(raw), what)) return NO;
    *out = LFPreservePointer(raw);
    return YES;
}

// proc of this process, by walking allproc (newest first). The profile stores
// allproc as an unslid kernelcache address.
static BOOL LFFindSelfProc(LFTokenWalk *walk, uint64_t *procOut) {
    const uint64_t slide = kslide();
    if (!slide || !gProfileExtra.allproc || !off_proc_p_pid ||
        !off_proc_p_proc_ro || !off_proc_ro_p_ucred ||
        !off_ucred_cr_label || !off_label_l_perpolicy_sandbox) {
        return LFFail(walk, @"the signed profile has no process/sandbox layout");
    }
    uint64_t proc = 0;
    if (!LFReadPointer(walk, gProfileExtra.allproc + slide, &proc,
                       "allproc")) return NO;
    const int32_t self = getpid();
    for (unsigned i = 0; proc && i < kMaximumListLength; ++i) {
        int32_t pid = -1;
        if (!LFRead(walk, proc + off_proc_p_pid, &pid, sizeof(pid),
                    "p_pid")) return NO;
        if (pid == self) {
            *procOut = proc;
            return YES;
        }
        if (!LFReadPointer(walk, proc, &proc, "p_list.le_next")) return NO;
    }
    return LFFail(walk, @"pid %d is not on allproc", self);
}

static BOOL LFFindExtension(LFTokenWalk *walk, uint64_t set,
                            const char *path, uint64_t *extensionOut) {
    const uint64_t wanted = strlen(path);
    for (unsigned bucket = 0; bucket < kExtensionBucketCount; ++bucket) {
        uint64_t node = 0;
        if (!LFReadPointer(walk, set + 8 * bucket, &node, "class bucket")) {
            return NO;
        }
        for (unsigned n = 0; node && n < kMaximumListLength; ++n) {
            uint64_t extension = 0;
            if (!LFReadPointer(walk, node + kClassNodeListOffset, &extension,
                               "class extensions")) return NO;
            for (unsigned e = 0; extension && e < kMaximumListLength; ++e) {
                uint64_t fields[2] = {0, 0};
                uint8_t type = 0xff;
                if (!LFRead(walk, extension + kExtensionTypeOffset, &type, 1,
                            "extension type") ||
                    !LFRead(walk, extension + kExtensionPathOffset, fields,
                            sizeof fields, "extension path")) return NO;
                if (type == 0 && fields[1] == wanted) {
                    char stored[PATH_MAX] = {0};
                    uint64_t storedPath = LFPreservePointer(fields[0]);
                    if (wanted < sizeof(stored) &&
                        LFRead(walk, storedPath, stored, (size_t)wanted,
                               "extension path bytes") &&
                        !memcmp(stored, path, (size_t)wanted)) {
                        *extensionOut = extension;
                        return YES;
                    }
                    if (walk->failure) return NO;
                }
                if (!LFReadPointer(walk, extension, &extension,
                                   "extension next")) return NO;
            }
            if (!LFReadPointer(walk, node, &node, "class next")) return NO;
        }
    }
    return LFFail(walk, @"own container extension %s was not found", path);
}

// Release the handle after widening the extension. The kernel then unlinks
// and frees the record, so the temporary path-length change does not survive
// the call.
BOOL SamaeTerminusKernelBegin(NSString **error) {
    @autoreleasepool {
        offsets_init();
        if (!terminus_profile_ready()) {
            const char *machinePtr = terminus_profile_current_machine();
            const char *buildPtr = terminus_profile_current_build();
            NSString *machine = machinePtr
                ? [NSString stringWithUTF8String:machinePtr] : @"?";
            NSString *build = buildPtr
                ? [NSString stringWithUTF8String:buildPtr] : @"?";
            if (error) {
                *error = [NSString stringWithFormat:
                    @"No signed Terminus profile is available for %@ / %@. Connect to the network once to fetch it.",
                    machine, build];
            }
            return NO;
        }
        int status = krw_init();
        if (status != 0) {
            if (error) {
                *error = [NSString stringWithFormat:
                    @"Terminus kernel initialization failed (%d).", status];
            }
            return NO;
        }
        SamaeTerminusKernelTaskRopSyncGlobals();
        return YES;
    }
}

void SamaeTerminusKernelEnd(void) {
    krw_fini();
}

NSDictionary<NSString *, NSString *> *SamaeTerminusKernelIssueTokens(
    NSArray<NSString *> *paths, NSString **failure) {
    LFTokenWalk state = {0};
    LFTokenWalk *walk = &state;
    NSMutableDictionary<NSString *, NSString *> *tokens =
        [NSMutableDictionary dictionary];

    if (!paths.count) {
        LFFail(walk, @"no token paths were requested");
        if (failure) *failure = walk->failure;
        return nil;
    }

    // An ordinary extension for a directory this process owns. The kernel
    // allocates a correctly linked extension and handle for it.
    char resolved[PATH_MAX];
    NSString *temporary = [NSTemporaryDirectory() stringByStandardizingPath];
    const char *own = realpath(temporary.fileSystemRepresentation, resolved);
    if (!own) own = temporary.fileSystemRepresentation;
    size_t ownLength = strlen(own);
    char ownPath[PATH_MAX];
    snprintf(ownPath, sizeof ownPath, "%s", own);
    while (ownLength > 1 && ownPath[ownLength - 1] == '/') {
        ownPath[--ownLength] = 0;
    }
    char *ownToken = sandbox_extension_issue_file(kReadWriteClass, ownPath, 0);
    int64_t handle = ownToken ? sandbox_extension_consume(ownToken) : -1;
    free(ownToken);
    if (handle < 0) {
        LFFail(walk, @"could not consume an extension for %s (errno %d)",
               ownPath, errno);
        if (failure) *failure = walk->failure;
        return nil;
    }

    uint64_t proc = 0, ro = 0, cred = 0, label = 0, sandbox = 0;
    uint64_t set = 0, extension = 0;
    BOOL located = LFFindSelfProc(walk, &proc);
    if (located) {
        located =
            LFReadPointer(walk, proc + off_proc_p_proc_ro, &ro, "p_proc_ro") &&
            LFReadPointer(walk, ro + off_proc_ro_p_ucred, &cred, "p_ucred") &&
            LFReadPointer(walk, cred + off_ucred_cr_label, &label,
                          "cr_label") &&
            LFReadPointer(walk, label + off_label_l_perpolicy_sandbox,
                          &sandbox, "sandbox slot") &&
            LFReadPointer(walk, sandbox + kSandboxExtensionSetOffset, &set,
                          "extension set");
    }
    if (located) {
        located = LFFindExtension(walk, set, ownPath, &extension);
    }

    BOOL patched = NO;
    if (located) {
        uint64_t lengthAddress = extension + kExtensionLengthOffset;
        if (kwrite64_exact(lengthAddress, 0) != 0) {
            LFFail(walk, @"could not widen the host extension");
        } else {
            uint64_t check = ~0ULL;
            if (!LFRead(walk, lengthAddress, &check, sizeof check,
                        "length readback")) {
                // Already reported by LFRead.
            } else if (check != 0) {
                LFFail(walk, @"length readback 0x%llx after clear", check);
            } else {
                patched = YES;
                for (NSString *path in paths) {
                    errno = 0;
                    char *token = sandbox_extension_issue_file(
                        kReadWriteClass, path.fileSystemRepresentation, 0);
                    if (token) {
                        tokens[path] = @(token);
                        free(token);
                    } else {
                        NSLog(@"[Terminus][SBX] token for %@ refused (errno %d)",
                              path, errno);
                    }
                }
            }
        }
    }

    int released = sandbox_extension_release(handle);
    if (!patched) {
        if (!walk->failure) {
            LFFail(walk, @"the sandbox extension walk did not complete");
        }
        if (failure) *failure = walk->failure;
        return nil;
    }
    if (released != 0) {
        LFFail(walk, @"could not release the temporary extension");
        if (failure) *failure = walk->failure;
        return nil;
    }
    if (failure) *failure = nil;
    return tokens.count ? tokens : nil;
}
