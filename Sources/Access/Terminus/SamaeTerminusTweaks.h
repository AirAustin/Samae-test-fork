// SPDX-License-Identifier: GPL-3.0-only
//
//  SamaeTerminusTweaks.h
//  Samae
//
//  Small, on-demand Terminus actions used by the Terminus-only tool sections.
//  Actions reuse the live Terminus backend and open Terminus's SpringBoard
//  session for that action: the Duo general session on current targets, or the
//  legacy RemoteCall session on the A13/39-bit route. The Duo session is
//  released as soon as the action finishes; keeping it open freezes SpringBoard
//  because it holds SpringBoard's main thread.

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
FOUNDATION_EXPORT BOOL SamaeTerminusGrantPath(
    NSString *path, NSString * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL SamaeTerminusSetFileMode(
    NSString *path, mode_t mode, NSString * _Nullable * _Nullable error);

/// Additional Terminus SpringBoard RemoteCall actions. These reuse the live
/// Terminus backend and open a SpringBoard session for the action, releasing it
/// when the action finishes. A later tweak needs a fresh app process because
/// Terminus's Duo worker accepts one session per process.
FOUNDATION_EXPORT BOOL SamaeTerminusSetStatusBarTimeFormat(
    NSString *format, NSString * _Nullable * _Nullable error);
/// Same as above, with an opt-in one-second SpringBoard timer when the format
/// contains seconds. Leave `liveSeconds` off for the low-power minute update.
FOUNDATION_EXPORT BOOL SamaeTerminusSetStatusBarTimeFormatLive(
    NSString *format, BOOL liveSeconds, NSString * _Nullable * _Nullable error);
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

/// Terminus SpringBoard tweaks driven through a per-action Terminus SpringBoard
/// session (Duo on current targets, legacy RemoteCall on A13).
FOUNDATION_EXPORT BOOL SamaeTerminusApplySBCustomizer(
    NSInteger dockIcons, NSInteger columns, NSInteger rows, BOOL hideLabels,
    BOOL arrangePages, NSInteger firstPageIcons, NSInteger otherPageIcons,
    BOOL autoDockApp, NSString * _Nullable dockAppBundleID,
    NSString * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL SamaeTerminusApplyAppSwitcherGrid(
    BOOL enable, NSString * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL SamaeTerminusApplyFloatingDock(
    BOOL enable, NSString * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL SamaeTerminusApplyLockedPreviews(
    BOOL enable, NSString * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL SamaeTerminusApplyStatBar(
    BOOL celsius, BOOL showNetwork, BOOL showCPU, BOOL showLabels,
    BOOL networkOnly, NSString * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL SamaeTerminusStopStatBar(
    NSString * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL SamaeTerminusApplyNSBar(
    NSInteger position, NSString * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL SamaeTerminusStopNSBar(
    NSString * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL SamaeTerminusApplyHideHomeBar(
    BOOL enable, NSString * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL SamaeTerminusApplyNiceBarLiteDefault(
    NSString * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL SamaeTerminusStopNiceBarLite(
    NSString * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL SamaeTerminusEnableJIT(
    NSString *bundleID, NSString * _Nullable * _Nullable error);

/// Applies Samae's one-shot SpringBoard tweaks in a single SpringBoard session.
/// Tweak selections that are off are put back when they still hold a journal
/// entry, so the toggles behave like a selection rather than an accumulation.
FOUNDATION_EXPORT BOOL SamaeTerminusApplyOneShotTweaks(
    BOOL disableAppLibrary, BOOL disableIconFlyIn, BOOL hideNewAppDots,
    BOOL zeroWakeAnimation, BOOL zeroBacklightFade, BOOL doubleTapToLock,
    BOOL hideDockBackground, BOOL hidePageDots,
    BOOL dragCoefficientEnabled, double dragCoefficient,
    NSString * _Nullable * _Nullable error);

/// Undoes every one-shot tweak that still has a journal entry in SpringBoard.
FOUNDATION_EXPORT BOOL SamaeTerminusUndoOneShotTweaks(
    NSString * _Nullable * _Nullable error);

/// Applies or restores Home Layout Extras (padding and icon scale) in one
/// SpringBoard session. Scale values are fractions: 1.0 is the stock size.
FOUNDATION_EXPORT BOOL SamaeTerminusApplyLayoutExtras(
    double homeExtraLeft, double homeExtraRight,
    double homeExtraTop, double homeExtraBottom,
    double dockExtraLeft, double dockExtraRight,
    double homeScale, double dockScale,
    NSString * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL SamaeTerminusRestoreLayoutExtras(
    NSString * _Nullable * _Nullable error);

/// Reads the device type and screen scale used by Home Layout Extras. Call on
/// the main thread before applying the layout.
FOUNDATION_EXPORT void SamaeTerminusPrepareLayoutExtras(void);

/// True while this process has a live Terminus kernel/ANE session or a
/// SpringBoard RemoteCall session that depends on it.
FOUNDATION_EXPORT BOOL SamaeTerminusKernelSessionActive(void);

/// Stop SpringBoard's Terminus session and release the ANE/KRW socket carrier.
/// The socket queue must be restored before iOS suspends or terminates Samae,
/// otherwise the kernel can panic in sbflush (uipc_socket2.c).
FOUNDATION_EXPORT void SamaeTerminusReleaseKernelSession(void);

NS_ASSUME_NONNULL_END
