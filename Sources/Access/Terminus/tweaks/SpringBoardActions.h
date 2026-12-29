// SPDX-License-Identifier: AGPL-3.0-only
//
//  SpringBoardActions.h
//  Samae
//
//  The SpringBoard runtime tweaks from Terminus's pe/rc.m that Samae's
//  Terminus tools expose. The rest of rc.m (status bar, JIT, XPC helpers,
//  Photos-backed options) is intentionally not vendored.

#import <Foundation/Foundation.h>
#import "RemoteCallShim.h"

int hide_icon_labels(RemoteCall *proc);
int set_dock_icon_count(RemoteCall *proc, int count);
int five_icon_dock(RemoteCall *proc);

void status_bar_time_format(RemoteCall *proc, const char *dateFormat);
int enable_upside_down(RemoteCall *proc);
int enable_debug_overlay(RemoteCall *proc);
int get_performance_hud(RemoteCall *proc);
int set_performance_hud(RemoteCall *proc, int selection);
bool patch_homescreen_grid(RemoteCall *proc, int cols, int rows);
