// SPDX-License-Identifier: AGPL-3.0-only
//
//  KernelBridge.h
//  Samae
//
//  Slim compatibility surface for the vendored Terminus TaskRop code. Terminus's
//  full datastore bridge is not vendored; the functions below are implemented
//  directly on the vendored Terminus libkrw/ANE stack.

#ifndef SAMAE_TERMINUS_KERNEL_BRIDGE_H
#define SAMAE_TERMINUS_KERNEL_BRIDGE_H

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

extern int control_socket;
extern int rw_socket;
extern uint64_t kernel_base;
extern uint64_t kernel_slide;

bool ds_is_ready(void);
uint64_t ds_get_kernel_base(void);
uint64_t ds_get_kernel_slide(void);
uint64_t ds_get_our_proc(void);
uint64_t ds_get_our_task(void);

bool ds_kread64_checked(uint64_t address, uint64_t *out);
uint64_t ds_kread64(uint64_t address);
uint32_t ds_kread32(uint64_t address);
uint16_t ds_kread16(uint64_t address);
uint8_t ds_kread8(uint64_t address);
void ds_kread(uint64_t address, void *buffer, uint64_t size);
void ds_kreadbuf(uint64_t addr, void *buf, uint64_t len);
uint64_t ds_kreadptr(uint64_t va);
uint64_t ds_kreadsmrptr(uint64_t va);

void ds_kwrite64(uint64_t address, uint64_t value);
bool ds_kwrite64_checked(uint64_t address, uint64_t value);
bool ds_kwrite64_exact(uint64_t address, uint64_t value);
void ds_kwrite32(uint64_t address, uint32_t value);
void ds_kwrite32_exact(uint64_t address, uint32_t value);
void ds_kwrite16(uint64_t addr, uint16_t val);
void ds_kwrite8(uint64_t addr, uint8_t val);
void ds_kwrite(uint64_t address, void *buffer, uint64_t size);
void ds_kwritebuf(uint64_t addr, const void *buf, uint64_t len);
void ds_kwritezoneelement(uint64_t dst, const void *src, uint64_t len);
uint64_t ds_kallocarrdec(uint64_t ptr);

bool ds_isvalid(uint64_t value);
bool ds_is_mapped(uint64_t address);
bool ds_supports_kcall(void);
int ds_krw_load_count(void);
uint64_t ds_get_pcbinfo(void);
uint64_t ds_get_rw_socket_pcb(void);

// Set by SamaeTerminusKernelBegin() once the kernel session is live.
void SamaeTerminusKernelTaskRopSyncGlobals(void);

#define SYSTEM_VERSION_GREATER_THAN_OR_EQUAL_TO(v) \
    ([[[UIDevice currentDevice] systemVersion] compare:v options:NSNumericSearch] != NSOrderedAscending)

#endif /* SAMAE_TERMINUS_KERNEL_BRIDGE_H */
