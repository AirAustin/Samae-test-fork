#import "SamaeJinSBNative.h"
#import "jinsb/ViewController.h"
#import "jinsb/Prefs.h"
#import "jinsb/Sources.h"
#import "jinsb/Bridge.h"
#include <signal.h>
#include <stdlib.h>

// JinSB's own app installs this from didFinishLaunching. The hooks point into
// this process, so SpringBoard must not keep calling them after it is killed
// by SIGTERM. Install it only when native mode is being entered.
static void SamaeJinSBNativeInstallTerminationWatch(void) {
    static dispatch_source_t term;
    signal(SIGTERM, SIG_IGN);
    term = dispatch_source_create(
        DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0,
        dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0));
    dispatch_source_set_event_handler(term, ^{
        if (g_rl_ready) rl_hooks_remove_all();
        exit(0);
    });
    dispatch_resume(term);
}

static void SamaeJinSBNativeLoadOnce(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        prefs_keep_copy();
        SamaeJinSBNativeInstallTerminationWatch();
    });
}

UIViewController *SamaeJinSBNativeCreateViewController(void) {
    SamaeJinSBNativeLoadOnce();

    UINavigationController *log = [[UINavigationController alloc]
        initWithRootViewController:[MainViewController new]];
    log.tabBarItem = [[UITabBarItem alloc] initWithTitle:T(@"Log")
        image:[UIImage systemImageNamed:@"text.alignleft"] tag:0];

    UINavigationController *tweaks = [[UINavigationController alloc]
        initWithRootViewController:[TweaksViewController new]];
    tweaks.tabBarItem = [[UITabBarItem alloc] initWithTitle:T(@"Tweaks")
        image:[UIImage systemImageNamed:@"slider.horizontal.3"] tag:1];

    UINavigationController *sources = [[UINavigationController alloc]
        initWithRootViewController:[SourcesViewController new]];
    sources.tabBarItem = [[UITabBarItem alloc] initWithTitle:T(@"Sources")
        image:[UIImage systemImageNamed:@"shippingbox"] tag:2];

    UITabBarController *tabs = [UITabBarController new];
    tabs.viewControllers = @[log, tweaks, sources];
    [log.viewControllers.firstObject loadViewIfNeeded];
    return tabs;
}

BOOL SamaeJinSBNativeRuntimeReady(void) {
    return g_rl_ready != 0;
}

void SamaeJinSBNativePrepare(void) {
    SamaeJinSBNativeLoadOnce();
}

void SamaeJinSBNativeApplicationWillTerminate(void) {
    if (g_rl_ready) rl_hooks_remove_all();
}
