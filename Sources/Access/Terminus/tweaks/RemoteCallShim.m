// SPDX-License-Identifier: AGPL-3.0-only
//
//  RemoteCallShim.m
//  Samae

#import "RemoteCallShim.h"
#import "remote_objc.h"

@implementation RemoteCall {
    RemoteCallSession *_session;
}

- (instancetype)initWithProcess:(NSString *)process
              useMigFilterBypass:(BOOL)useMigFilterBypass {
    self = [super init];
    if (!self) return nil;
    _session = [[RemoteCallSession alloc] initWithProcess:process
                                       useMigFilterBypass:useMigFilterBypass];
    if (!_session) return nil;
    return self;
}

- (RemoteCallSession *)session { return _session; }

- (int)destroyRemoteCall {
    int result = _session ? [_session destroyRemoteCall] : 0;
    _session = nil;
    return result;
}

- (NSUInteger)doRemoteCallStableWithTimeout:(int)timeout
                               functionName:(char *)name
                            functionPointer:(void *)ptr
                                      args:(uint64_t *)args
                                  argCount:(NSUInteger)argCount {
    if (!_session) return 0;
    uint64_t a[8] = {0};
    NSUInteger count = MIN(argCount, (NSUInteger)8);
    for (NSUInteger i = 0; i < count; i++) a[i] = args[i];
    return (NSUInteger)[_session doRemoteCallStableWithTimeout:timeout
                                               functionAddress:(uint64_t)(uintptr_t)ptr
                                                  functionName:name
                                                            x0:a[0] x1:a[1]
                                                            x2:a[2] x3:a[3]
                                                            x4:a[4] x5:a[5]
                                                            x6:a[6] x7:a[7]];
}
@end

uint64_t remote_sel(RemoteCall *proc, const char *name) {
    return proc.session ? r_session_sel(proc.session, name) : 0;
}

uint64_t remote_getClass(RemoteCall *proc, const char *name) {
    return proc.session ? r_session_class(proc.session, name) : 0;
}

uint64_t remote_msg(RemoteCall *proc, uint64_t obj, uint64_t sel,
                    uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3) {
    return proc.session
        ? r_session_msg(proc.session, obj, sel, a0, a1, a2, a3) : 0;
}

uint64_t remote_NSString(RemoteCall *proc, const char *str) {
    return proc.session ? r_session_nsstr_retained(proc.session, str) : 0;
}
