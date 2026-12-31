#import "JinSBFramework.h"
#import <dlfcn.h>
#import <pthread.h>

NSBundle *jinsbResourceBundle(void) {
    static NSBundle *bundle;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        bundle = [NSBundle bundleForClass:NSClassFromString(@"MainViewController")];
        if (!bundle) bundle = [NSBundle bundleForClass:NSClassFromString(@"TweaksViewController")];
        if (!bundle) bundle = NSBundle.mainBundle;
    });
    return bundle;
}

const struct mach_header_64 *jinsbOwnHeader(void) {
    static const struct mach_header_64 *header;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Dl_info info;
        if (dladdr((const void *)&jinsbOwnHeader, &info) && info.dli_fbase) {
            header = (const struct mach_header_64 *)info.dli_fbase;
        }
    });
    return header;
}
