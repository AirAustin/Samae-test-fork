// SPDX-License-Identifier: GPL-3.0-only
//
//  TerminusTweaks.h
//  Samae
//
//  Small, on-demand Terminus actions used by the Terminus-only tool sections.
//  The normal file-access bridge stops the kernel session after it caches the
//  sandbox tokens, so each action here opens a short session of its own.

#import <Foundation/Foundation.h>
#import <sys/types.h>

NS_ASSUME_NONNULL_BEGIN

/// Applies a dock icon count (5 for the 5 App Dock tool) through SpringBoard
/// RemoteCall. Returns NO and fills `error` on failure.
FOUNDATION_EXPORT BOOL SamaeTerminusSetDockIcons(NSInteger count,
                                                 NSString * _Nullable * _Nullable error);

/// Hides Home Screen icon labels through SpringBoard RemoteCall.
FOUNDATION_EXPORT BOOL SamaeTerminusHideIconLabels(
    NSString * _Nullable * _Nullable error);

/// Replaces a read-only system file through its vnode-backed mapping. Used by
/// Font Overwrite; the target file must exist and be at least as large as
/// `data`. Returns NO and fills `error` on failure.
FOUNDATION_EXPORT BOOL SamaeTerminusOverwriteFile(
    NSString *path, NSData *data,
    NSString * _Nullable * _Nullable error);

/// Sets uid/gid on a file through its APFS fsnode. Used only as a fallback
/// when a sideloaded app bundle is not writable as the current user.
FOUNDATION_EXPORT BOOL SamaeTerminusSetFileOwner(
    NSString *path, uid_t uid, gid_t gid,
    NSString * _Nullable * _Nullable error);

/// Additional Terminus SpringBoard RemoteCall actions. Each opens and tears
/// down its own Terminus kernel + RemoteCall session.
FOUNDATION_EXPORT BOOL SamaeTerminusSetStatusBarTimeFormat(
    NSString *format, NSString * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL SamaeTerminusSetHomeScreenGrid(
    NSInteger columns, NSInteger rows, NSString * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL SamaeTerminusEnableUpsideDown(
    NSString * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL SamaeTerminusEnableDebugOverlay(
    NSString * _Nullable * _Nullable error);
FOUNDATION_EXPORT NSInteger SamaeTerminusGetPerformanceHUD(
    NSString * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL SamaeTerminusSetPerformanceHUD(
    NSInteger selection, NSString * _Nullable * _Nullable error);

NS_ASSUME_NONNULL_END
