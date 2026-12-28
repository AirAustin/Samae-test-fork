// SPDX-License-Identifier: AGPL-3.0-only
//
//  TerminusKernel.h
//  Samae
//
//  Bridge to the vendored Terminus signed-profile F2/ANE kernel stack. The
//  stack is separate from Samae's older Terminus engine and keeps its own
//  kernel session. TerminusAccess uses it to mint the cached sandbox tokens
//  that the rest of Samae consumes.

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT BOOL SamaeTerminusKernelBegin(NSString * _Nullable * _Nullable error);
FOUNDATION_EXPORT void SamaeTerminusKernelEnd(void);

/// Must be called between Begin and End. Returns path -> sandbox token.
FOUNDATION_EXPORT NSDictionary<NSString *, NSString *> * _Nullable
SamaeTerminusKernelIssueTokens(NSArray<NSString *> *paths,
                       NSString * _Nullable * _Nullable failure);

NS_ASSUME_NONNULL_END
