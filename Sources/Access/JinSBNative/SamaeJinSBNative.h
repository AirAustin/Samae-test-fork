// SamaeJinSBNative.h - facade for the embedded JinSB 1.0.13 native runtime.
#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN

/// Builds the JinSB log, tweak and source tabs. The returned controller is retained
/// by the caller; the runtime itself is process-scoped.
FOUNDATION_EXPORT UIViewController *SamaeJinSBNativeCreateViewController(void);

/// YES once JinSB has installed its SpringBoard hook channel.
FOUNDATION_EXPORT BOOL SamaeJinSBNativeRuntimeReady(void);

/// Loads the settings copy. Safe to call more than once.
FOUNDATION_EXPORT void SamaeJinSBNativePrepare(void);

/// Removes the hook gate on app termination. The process exit releases the
/// hook channel; the dead-man timer is the fallback for a force quit.
FOUNDATION_EXPORT void SamaeJinSBNativeApplicationWillTerminate(void);

NS_ASSUME_NONNULL_END
