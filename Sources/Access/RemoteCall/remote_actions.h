// SPDX-License-Identifier: GPL-3.0-only
//
//  remote_actions.h
//  Samae
//
//  SpringBoard actions executed through the Terminus RemoteCall demo paths.
//  The legacy engine serves 39-bit targets; the Duo engine serves the 42-bit
//  targets. Callers open/close the Terminus kernel session around these calls.

#import <Foundation/Foundation.h>
#import "krw.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, RCSBAction) {
    RCSBActionDock = 1,
    RCSBActionHideLabels = 2,
};

/// Runs on an already-resolved legacy RemoteCall layout. `rc_compat_init()`
/// and the bulk-session lease must be active. Returns 0 on success.
FOUNDATION_EXPORT int rc_legacy_perform(RCSBAction action, NSInteger count,
                                        krw_log_block_t _Nullable logger,
                                        NSString * _Nullable * _Nullable error);

/// Runs on an already-initialized Duo layout with the worker I/O attached.
/// Returns 0 on success.
FOUNDATION_EXPORT int rc_duo_perform(RCSBAction action, NSInteger count,
                                     krw_log_block_t _Nullable logger,
                                     NSString * _Nullable * _Nullable error);

NS_ASSUME_NONNULL_END
