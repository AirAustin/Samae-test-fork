// SPDX-License-Identifier: AGPL-3.0-only
//
//  Adapted for Samae from the RepoTweaks engine and source-fetch code in
//  https://github.com/kolbicz/Cyanide-terminus. The downloaded packages come
//  from third-party sources added by the user.
//

//
//  SamaeTerminusRepo.h
//

#ifndef SamaeTerminusRepo_h
#define SamaeTerminusRepo_h

#import <stdbool.h>
#import <Foundation/Foundation.h>

// User switch for the whole repo feature (Settings > Launch Options): the
// Sources tab, repo packages, background source refresh, and running repo
// tweaks in Apply. Default On. Local QuickLoader .js files are unaffected.
extern NSString * const kRepoSourcesEnabledKey;
extern NSString * const RepoSourcesEnabledDidChangeNotification;
bool samaeTerminusRepo_sources_enabled(void);

// Runs all enabled tweaks during the RUN 4/4 sequence
bool samaeTerminusRepo_apply_in_session(void);

// Fetches the JSON from the given URL and caches it. Refresh only updates an
// existing source: if the URL is not (or no longer) in the saved source list
// the result is dropped and completion reports failure. Use
// samaeTerminusRepo_add_repo for a user-initiated Add Source. Completion runs on main.
void samaeTerminusRepo_refresh_repo(NSString *repoURL, void (^completion)(BOOL success, NSString *message));
void samaeTerminusRepo_add_repo(NSString *repoURL, void (^completion)(BOOL success, NSString *message));
void samaeTerminusRepo_seed_default_repos(void);

NSString *samaeTerminusRepo_storage_key(NSString *repoURL, NSString *tweakId);
NSString *samaeTerminusRepo_enabled_defaults_key(NSString *repoURL, NSString *tweakId);
NSString *samaeTerminusRepo_script_defaults_key(NSString *repoURL, NSString *tweakId);
NSString *samaeTerminusRepo_values_defaults_key(NSString *repoURL, NSString *tweakId);
// NO when the cached script came from a different scriptURL than the feed now
// lists (its replacement failed to download): don't run it.
BOOL samaeTerminusRepo_cached_script_is_current(NSString *repoURL, NSString *tweakId);

// Downloads the raw .js code for a specific repository tweak
void samaeTerminusRepo_download_script(NSString *repoURL, NSString *tweakId, NSString *scriptURL, void (^completion)(BOOL success));
BOOL samaeTerminusRepo_download_script_sync(NSString *repoURL,
                                     NSString *tweakId,
                                     NSString *scriptURL,
                                     NSTimeInterval timeout,
                                     NSString **message);
void samaeTerminusRepo_cancel_tweak(NSString *repoURL, NSString *tweakId);
// Stops a tweak and removes everything stored for it (script, values,
// installed version, QuickLoader copy, and a built-in tweak it switched on).
// Used when its source drops it or is deleted. Call on main; caller syncs.
void samaeTerminusRepo_forget_tweak(NSString *repoURL, NSString *tweakId);
// The built-in tweak's enabled key for a repo package backed by one, or nil.
// Non-nil only for a reserved built-in id listed by the built-in source.
NSString *samaeTerminusRepo_native_enabled_key(NSString *repoURL, NSString *tweakId);
// Call when the user deletes a source, so a deleted default is not seeded back.
void samaeTerminusRepo_note_source_removed_by_user(NSString *repoURL);

bool samaeTerminusRepo_stop_in_session(void);

typedef NS_ENUM(NSInteger, SamaeTerminusRepoRefreshStatus) {
    SamaeTerminusRepoRefreshStatusFailure = 0,
    SamaeTerminusRepoRefreshStatusSuccess = 1,
    SamaeTerminusRepoRefreshStatusPartial = 2,
};

void samaeTerminusRepo_refresh_all_sources(void (^completion)(SamaeTerminusRepoRefreshStatus status,
                                                       NSArray<NSString *> *messages));
// Whether a refresh of all sources is running, and whether the last refresh of
// one source failed since the app was opened. Main thread only.
BOOL samaeTerminusRepo_refreshing_all_sources(void);
BOOL samaeTerminusRepo_last_refresh_failed(NSString *repoURL);
NSUInteger samaeTerminusRepo_available_update_count(void);
NSString *samaeTerminusRepo_installed_version_key(NSString *repoURL, NSString *tweakId);
NSTimeInterval samaeTerminusRepo_seen_timestamp(NSString *repoURL, NSString *tweakId);
NSComparisonResult samaeTerminusRepo_compare_versions(NSString *a, NSString *b);
NSString *samaeTerminusRepo_compatibility_note(NSDictionary *tweak);
NSString *samaeTerminusRepo_unsupported_reason(NSDictionary *tweak);

extern NSString * const SamaeTerminusRepoDidRefreshNotification;

#endif /* SamaeTerminusRepo_h */
