// SPDX-License-Identifier: AGPL-3.0-only
//
//  KernelBridge.m
//  Samae
//
//  Implements the tiny ds_* kernel-bridge subset used by Terminus's TaskRop
//  RemoteCall and utility code, on top of the Terminus kernel primitives.

#import <Foundation/Foundation.h>
#import <mach/mach.h>
#import <mach/machine.h>
#import <sys/sysctl.h>
#import <unistd.h>
#import <string.h>

#import "KernelBridge.h"
#import "../krw.h"
#import "../offsets.h"
#import "../offsets_profile.h"

int control_socket = -1;
int rw_socket = -1;
uint64_t kernel_base = 0;
uint64_t kernel_slide = 0;

void SamaeTerminusKernelTaskRopSyncGlobals(void) {
    kernel_slide = kslide();
    kernel_base = ksym("kernel_base");
}

bool ds_is_ready(void) {
    const krw_ctx_t *ctx = krw_ctx();
    return ctx && ctx->ready;
}

uint64_t ds_get_kernel_base(void) {
    SamaeTerminusKernelTaskRopSyncGlobals();
    return kernel_base;
}

uint64_t ds_get_kernel_slide(void) {
    SamaeTerminusKernelTaskRopSyncGlobals();
    return kernel_slide;
}

uint64_t ds_get_our_proc(void) {
    const krw_ctx_t *ctx = krw_ctx();
    return ctx ? ctx->proc : 0;
}

uint64_t ds_get_our_task(void) {
    const krw_ctx_t *ctx = krw_ctx();
    return ctx ? ctx->task : 0;
}

bool is_pac_supported(void) {
    cpu_subtype_t subtype = 0;
    size_t size = sizeof(subtype);
    if (sysctlbyname("hw.cpusubtype", &subtype, &size, NULL, 0) != 0) return false;
    return subtype == CPU_SUBTYPE_ARM64E;
}

bool ds_kread64_checked(uint64_t address, uint64_t *out) {
    uint64_t last = 0;
    for (int i = 0; i < 8; i++) {
        uint64_t a = 0, b = 0;
        if (kread64(address, &a) == 0) {
            last = a;
            if (kread64(address, &b) == 0) {
                if (a == b) {
                    if (out) *out = a;
                    return true;
                }
                last = b;
            }
        }
        usleep(500);
    }
    if (out) *out = last;
    return false;
}

uint64_t ds_kread64(uint64_t address) {
    uint64_t value = 0;
    if (ds_kread64_checked(address, &value)) return value;
    return value;
}

uint32_t ds_kread32(uint64_t address) {
    uint64_t base = address & ~7ULL;
    uint64_t value = ds_kread64(base);
    return (uint32_t)(value >> ((address & 7ULL) * 8));
}

uint16_t ds_kread16(uint64_t address) {
    uint64_t base = address & ~7ULL;
    uint64_t value = ds_kread64(base);
    return (uint16_t)(value >> ((address & 7ULL) * 8));
}

uint8_t ds_kread8(uint64_t address) {
    uint64_t base = address & ~7ULL;
    uint64_t value = ds_kread64(base);
    return (uint8_t)(value >> ((address & 7ULL) * 8));
}

void ds_kread(uint64_t address, void *buffer, uint64_t size) {
    if (!buffer || !size) return;
    uint8_t *dst = (uint8_t *)buffer;
    while (size > 0) {
        uint64_t base = address & ~7ULL;
        uint64_t value = ds_kread64(base);
        size_t offset = (size_t)(address & 7ULL);
        size_t count = 8 - offset;
        if (count > size) count = (size_t)size;
        memcpy(dst, ((uint8_t *)&value) + offset, count);
        dst += count;
        address += count;
        size -= count;
    }
}

void ds_kreadbuf(uint64_t addr, void *buf, uint64_t len) {
    ds_kread(addr, buf, len);
}

bool ds_kwrite64_checked(uint64_t address, uint64_t value) {
    for (int i = 0; i < 6; i++) {
        if (kwrite64(address, value) == 0) {
            uint64_t back = 0;
            if (kread64(address, &back) == 0 && back == value) return true;
        }
        usleep(500);
    }
    return false;
}

void ds_kwrite64(uint64_t address, uint64_t value) {
    (void)ds_kwrite64_checked(address, value);
}

bool ds_kwrite64_exact(uint64_t address, uint64_t value) {
    return kwrite64_exact(address, value) == 0;
}

void ds_kwrite32(uint64_t address, uint32_t value) {
    for (int i = 0; i < 4; i++) {
        if (kwrite32(address, value) != 0) continue;
        uint32_t back = 0;
        if (kread32(address, &back) == 0 && back == value) return;
    }
}

void ds_kwrite32_exact(uint64_t address, uint32_t value) {
    (void)kwrite32_exact(address, value);
}

void ds_kwrite16(uint64_t address, uint16_t value) {
    for (int i = 0; i < 4; i++) {
        if (kwrite16(address, value) != 0) continue;
        uint16_t back = 0;
        if (kread16(address, &back) == 0 && back == value) return;
    }
}

void ds_kwrite8(uint64_t address, uint8_t value) {
    for (int i = 0; i < 4; i++) {
        if (kwrite8(address, value) != 0) continue;
        uint8_t back = 0;
        if (kread8(address, &back) == 0 && back == value) return;
    }
}

void ds_kwrite(uint64_t address, void *buffer, uint64_t size) {
    if (size && buffer) (void)kwrite_buf(address, buffer, (size_t)size);
}

void ds_kwritebuf(uint64_t addr, const void *buf, uint64_t len) {
    if (len && buf) (void)kwrite_buf(addr, buf, (size_t)len);
}

void ds_kwritezoneelement(uint64_t dst, const void *src, uint64_t len) {
    if (len && src) (void)kwrite_buf(dst, src, (size_t)len);
}

uint64_t ds_kreadptr(uint64_t va) {
    return terminus_profile_preserve_ptr(ds_kread64(va));
}

uint64_t ds_kreadsmrptr(uint64_t va) {
    uint64_t value = ds_kreadptr(va);
    uint64_t bits = (smr_base << (62 - t1sz_boot));
    if ((value & bits) == 0) {
        return ((value & (0xFFFFFFFFFFFFC000 & ~bits)) | bits);
    }
    return (value & 0xFFFFFFFFFFFFFFE0);
}

uint64_t ds_kallocarrdec(uint64_t ptr) {
    uint64_t shift = 64 - t1sz_boot - 1;
    uint64_t zone_mask = 1ULL << shift;
    if (ptr & zone_mask) {
        ptr &= ~0x1FULL;
    } else {
        ptr &= ~0x3FFFULL;
        ptr |= zone_mask;
    }
    return ptr;
}

bool ds_isvalid(uint64_t value) {
    if (!value) return false;
    if (terminus_profile_is_kptr(value)) return true;
    uint64_t preserved = terminus_profile_preserve_ptr(value);
    if (preserved && terminus_profile_is_kptr(preserved)) return true;
    uint64_t canonical = terminus_profile_normalize_ptr(value);
    uint16_t top = (canonical >> 48) & 0xFFFF;
    if (top == 0xFFFE && !terminus_profile_is_wide_va()) return true;
    return false;
}

bool ds_is_mapped(uint64_t address) {
    return krw_is_mapped(address) != 0;
}

bool ds_supports_kcall(void) {
    return false;
}

int ds_krw_load_count(void) {
    return krw_load_count();
}

uint64_t ds_get_pcbinfo(void) {
    return 0;
}

uint64_t ds_get_rw_socket_pcb(void) {
    return 0;
}
