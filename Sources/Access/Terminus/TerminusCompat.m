// SPDX-License-Identifier: AGPL-3.0-only
//
//  TerminusCompat.m
//  Samae
//
//  Minimal glue between Cyanide's Terminus adapter and Samae. The Terminus
//  backend owns the kernel session; these helpers route Cyanide's legacy
//  early_kread/early_kwrite surface through it, provide boot identity for its
//  RemoteCall cache, and implement logging without Cyanide's UI.

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <stdarg.h>
#import <stdbool.h>
#import <stdatomic.h>
#import <string.h>
#import <strings.h>
#import <unistd.h>
#import <pthread.h>
#import <sys/sysctl.h>
#import <sys/time.h>
#import <mach/mach.h>

#import "LogTextView.h"
#import "kexploit/terminus_backend.h"
#import "kexploit/terminus_a13_legacy.h"
#import "kexploit/terminus_sbx.h"
#import "kexploit/kutils.h"
#import "kexploit/kexploit_opa334.h"

extern bool terminus_backend_install_helper_with_handoff(bool handoff);
extern bool terminus_backend_install_helper(void);

// MARK: - Logging

static BOOL gVerboseLog = NO;
static pthread_mutex_t gLogLock = PTHREAD_MUTEX_INITIALIZER;

void log_init(void) {}
void log_set_verbose(BOOL enabled) { gVerboseLog = enabled; }
BOOL log_verbose_enabled(void) { return gVerboseLog; }
void log_session_begin(void) {}
void log_session_end(void) {}
void log_session_run_finished(void) {}
BOOL log_session_critical_begin(void) { return YES; }
void log_session_critical_end(BOOL switched) { (void)switched; }
void log_live_flush(void) { fflush(stdout); fflush(stderr); }
void log_set_rc_filter(BOOL hideRoutineRemoteCall) { (void)hideRoutineRemoteCall; }

void log_write(const char *msg) {
    if (!msg) return;
    pthread_mutex_lock(&gLogLock);
    fputs(msg, stderr);
    fflush(stderr);
    pthread_mutex_unlock(&gLogLock);
}

void log_write_raw_no_timestamp(const char *msg) { log_write(msg); }
void log_session_flush(void) { log_live_flush(); }

void log_user(const char *fmt, ...) {
    char line[2048];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(line, sizeof(line), fmt ?: "", ap);
    va_end(ap);
    log_write(line);
}

// MARK: - Terminus-backed early kread/kwrite

static _Atomic int gNonfatalDepth = 0;
static _Atomic bool gOpError = false;
static _Atomic uint64_t gOpErrorCount = 0;

uint64_t g_kernel_base = 0;
uint64_t g_kernel_slide = 0;
int rwSocket = -1;
int controlSocket = -1;
uint64_t rwSocketPcb = 0;
uint64_t controlSocketPcb = 0;

bool krw_batch_begin(void) { return true; }
void krw_batch_end(void) {}

static void note_op_error(const char *what, uint64_t address) {
    bool expected = false;
    if (!atomic_compare_exchange_strong(&gOpError, &expected, true)) return;
    atomic_fetch_add(&gOpErrorCount, 1);
    printf("[Terminus] kernel %s failed at %#llx\n", what, address);
}

void krw_set_nonfatal(bool on) {
    if (on) atomic_fetch_add(&gNonfatalDepth, 1);
    else {
        int old = atomic_load(&gNonfatalDepth);
        if (old > 0) atomic_fetch_sub(&gNonfatalDepth, 1);
    }
}

bool krw_op_error(void) { return atomic_load(&gOpError); }
void krw_op_error_clear(void) { atomic_store(&gOpError, false); }
uint64_t krw_op_error_count(void) { return atomic_load(&gOpErrorCount); }

static bool terminus_canonical_kernel_addr(uint64_t address) {
    uint64_t normalized = address | 0x0f00000000000000ULL;
    return (normalized & 0xffff800000000000ULL) == 0xffff800000000000ULL;
}

static void sync_kernel_globals(void) {
    g_kernel_base = terminus_backend_kernel_base();
    g_kernel_slide = terminus_backend_kernel_slide();
}

bool kexploit_krw_ready(void) {
    bool ready = terminus_backend_is_ready();
    if (ready) sync_kernel_globals();
    return ready;
}

bool kexploit_krw_session_active(void) {
    return terminus_backend_is_active() || terminus_backend_is_helper_client();
}

bool kexploit_krw_peek_live(void) {
    return terminus_backend_is_active() || terminus_backend_is_helper_client();
}

int kexploit_opa334(void) {
    if (terminus_backend_is_active()) {
        sync_kernel_globals();
        return 0;
    }
    int result = terminus_backend_start();
    if (result == 0) sync_kernel_globals();
    return result;
}

bool kexploit_terminal_cleanup(void) {
    bool clean = terminus_backend_shutdown();
    g_kernel_base = 0;
    g_kernel_slide = 0;
    return clean;
}

void kexploit_preflight_cleanup(void) {}
void kexploit_set_full_run_notice(void (^notice)(void)) { (void)notice; }

bool early_kread_checked(uint64_t where, void *read_buf, size_t size) {
    if (!read_buf || size == 0 || where + size - 1 < where ||
        !terminus_canonical_kernel_addr(where) ||
        !terminus_canonical_kernel_addr(where + size - 1)) {
        note_op_error("read range invalid", where);
        if (read_buf && size) memset(read_buf, 0, size);
        return false;
    }
    if (terminus_backend_read(where, read_buf, size) != 0) {
        note_op_error("read", where);
        memset(read_buf, 0, size);
        return false;
    }
    return true;
}

void early_kread(uint64_t where, void *read_buf, size_t size) {
    (void)early_kread_checked(where, read_buf, size);
}

uint64_t early_kread64(uint64_t where) {
    uint64_t value = 0;
    early_kread(where, &value, sizeof(value));
    return value;
}

bool early_kwrite32bytes_checked(uint64_t where, const uint8_t writeBuf[EARLY_KRW_LENGTH]) {
    if (!writeBuf || where + EARLY_KRW_LENGTH - 1 < where ||
        !terminus_canonical_kernel_addr(where) ||
        !terminus_canonical_kernel_addr(where + EARLY_KRW_LENGTH - 1)) {
        note_op_error("write range invalid", where);
        return false;
    }
    if (terminus_backend_write(where, writeBuf, EARLY_KRW_LENGTH) != 0) {
        note_op_error("write", where);
        return false;
    }
    return true;
}

void early_kwrite32bytes(uint64_t where, uint8_t writeBuf[EARLY_KRW_LENGTH]) {
    (void)early_kwrite32bytes_checked(where, writeBuf);
}

void early_kwritebuf(uint64_t where, const void *writeBuf, size_t size) {
    if (size > EARLY_KRW_LENGTH) {
        note_op_error("oversize write", where);
        return;
    }
    if (size == 0 || !writeBuf) return;
    uint64_t pageMask = (uint64_t)vm_page_size - 1;
    uint64_t realEnd = where + EARLY_KRW_LENGTH - 1;
    int64_t offset = 0;
    if ((where & ~pageMask) != (realEnd & ~pageMask)) {
        offset = (int64_t)(EARLY_KRW_LENGTH - size);
    }
    uint8_t tmpBuf[EARLY_KRW_LENGTH];
    if (!early_kread_checked((uint64_t)((int64_t)where - offset), tmpBuf, EARLY_KRW_LENGTH)) {
        note_op_error("write prerequisite read", where);
        return;
    }
    memcpy(&tmpBuf[offset], writeBuf, size);
    early_kwrite32bytes((uint64_t)((int64_t)where - offset), tmpBuf);
}

void early_kwrite64(uint64_t where, uint64_t what) {
    early_kwritebuf(where, &what, sizeof(what));
}

// MARK: - Boot identity used by RemoteCall's saved-thread cache

NSString *krw_persistence_current_boot_uuid(void) {
    char uuid[64] = {0};
    size_t len = sizeof(uuid) - 1;
    if (sysctlbyname("kern.bootsessionuuid", uuid, &len, NULL, 0) != 0 || uuid[0] == '\0')
        return nil;
    return [NSString stringWithUTF8String:uuid];
}

long long krw_persistence_current_boot_time_sec(void) {
    struct timeval boot = {0};
    int mib[2] = { CTL_KERN, KERN_BOOTTIME };
    size_t len = sizeof(boot);
    if (sysctl(mib, 2, &boot, &len, NULL, 0) != 0 || len != sizeof(boot)) return -1;
    return (long long)boot.tv_sec;
}

bool krw_persistence_stamps_match_current_boot(NSString *savedUUID,
                                               NSNumber *savedBootTimeSec) {
    NSString *bootUUID = krw_persistence_current_boot_uuid();
    if ([savedUUID isKindOfClass:NSString.class] && savedUUID.length > 0 && bootUUID)
        return [savedUUID isEqualToString:bootUUID];
    long long boot = krw_persistence_current_boot_time_sec();
    if (![savedBootTimeSec isKindOfClass:NSNumber.class] || boot < 0 ||
        llabs(savedBootTimeSec.longLongValue - boot) > 120)
        return false;
    return true;
}

int procmgr_task_thread_count_offset(void) { return -1; }

bool terminus_backend_install_helper(void) { return false; }
bool terminus_backend_install_helper_with_handoff(bool handoff) {
    (void)handoff;
    return false;
}
