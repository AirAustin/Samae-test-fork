// JinSBFramework.h - keeps the embedded runtime's image and resources separate
// from the host app's main executable and bundle.
#ifndef JINSB_FRAMEWORK_H
#define JINSB_FRAMEWORK_H
#import <Foundation/Foundation.h>
#import <mach-o/loader.h>

// The upstream runtime tag embedded in this framework.
#define JINSB_RUNTIME_VERSION @"1.0.13"
#ifdef __cplusplus
extern "C" {
#endif
NSBundle *jinsbResourceBundle(void);
const struct mach_header_64 *jinsbOwnHeader(void);
#ifdef __cplusplus
}
#endif
#endif
