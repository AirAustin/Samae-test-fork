// SPDX-License-Identifier: AGPL-3.0-only
//
//  offsets_globals.m
//  Samae
//
//  The signed-profile loader writes its offsets into these globals. Only the
//  globals and the minimal VA/PAC setup are needed by the Terminus kernel
//  backend; Terminus's XPF/libgrabkernel offset helpers are intentionally not
//  vendored here.

#include <stdint.h>
#include <sys/sysctl.h>
#include <mach/machine.h>
#include "offsets.h"
#include "offsets_profile.h"

uint32_t off_inpcb_inp_list_le_next = 0;
uint32_t off_inpcb_inp_pcbinfo = 0;
uint32_t off_inpcb_inp_socket = 0;
uint32_t off_inpcb_inp_depend6_inp6_icmp6filt = 0;
uint32_t off_inpcb_inp_depend6_inp6_chksum = 0;
uint32_t off_inpcbinfo_ipi_zone = 0;
uint32_t off_socket_so_usecount = 0;
uint32_t off_socket_so_proto = 0;
uint32_t off_socket_so_background_thread = 0;
uint32_t off_protosw_pr_input = 0;
uint32_t off_kalloc_type_view_kt_zv_zv_name = 0;
uint32_t off_thread_t_tro = 0;
uint32_t off_thread_ro_tro_proc = 0;
uint32_t off_thread_ro_tro_task = 0;
uint32_t off_thread_machine_upcb = 0;
uint32_t off_thread_machine_contextdata = 0;
uint32_t off_thread_ctid = 0;
uint32_t off_thread_options = 0;
uint32_t off_thread_mutex_lck_mtx_data = 0;
uint32_t off_thread_machine_kstackptr = 0;
uint32_t off_thread_machine_jop_pid = 0;
uint32_t off_thread_machine_rop_pid = 0;
uint32_t off_thread_guard_exc_info_code = 0;
uint32_t off_thread_mach_exc_info_code = 0;
uint32_t off_thread_mach_exc_info_os_reason = 0;
uint32_t off_thread_mach_exc_info_exception_type = 0;
uint32_t off_thread_ast = 0;
uint32_t off_thread_task_threads_next = 0;
uint32_t off_proc_p_list_le_next = 0;
uint32_t off_proc_p_list_le_prev = 0;
uint32_t off_proc_p_proc_ro = 0;
uint32_t off_proc_p_pid = 0;
uint32_t off_proc_p_fd = 0;
uint32_t off_proc_p_flag = 0;
uint32_t off_proc_p_textvp = 0;
uint32_t off_proc_p_name = 0;
uint32_t off_proc_ro_pr_task = 0;
uint32_t off_proc_ro_p_ucred = 0;
uint32_t off_ucred_cr_label = 0;
uint32_t off_task_itk_space = 0;
uint32_t off_task_threads_next = 0;
uint32_t off_task_task_exc_guard = 0;
uint32_t off_task_map = 0;
uint32_t off_filedesc_fd_ofiles = 0;
uint32_t off_filedesc_fd_cdir = 0;
uint32_t off_fileproc_fp_glob = 0;
uint32_t off_fileglob_fg_data = 0;
uint32_t off_fileglob_fg_flag = 0;
uint32_t off_vnode_v_ncchildren_tqh_first = 0;
uint32_t off_vnode_v_nclinks_lh_first = 0;
uint32_t off_vnode_v_parent = 0;
uint32_t off_vnode_v_data = 0;
uint32_t off_vnode_v_name = 0;
uint32_t off_vnode_v_usecount = 0;
uint32_t off_vnode_v_iocount = 0;
uint32_t off_vnode_v_writecount = 0;
uint32_t off_vnode_v_flag = 0;
uint32_t off_vnode_v_mount = 0;
uint32_t off_mount_mnt_flag = 0;
uint32_t off_namecache_nc_vp = 0;
uint32_t off_namecache_nc_child_tqe_next = 0;
uint32_t off_namecache_nc_name = 0;
uint32_t off_namecache_nc_dvp = 0;
uint32_t off_arm_saved_state64_lr = 0;
uint32_t off_arm_saved_state64_pc = 0;
uint32_t off_arm_saved_state_uss_ss_64 = 0;
uint32_t off_ipc_space_is_table = 0;
uint32_t off_ipc_entry_ie_object = 0;
uint32_t off_ipc_port_ip_kobject = 0;
uint32_t off_arm_kernel_saved_state_sp = 0;
uint32_t off_vm_map_hdr = 0;
uint32_t off_vm_map_header_nentries = 0;
uint32_t off_vm_map_entry_links_next = 0;
uint32_t off_vm_map_entry_vme_object_or_delta = 0;
uint32_t off_vm_map_entry_vme_alias = 0;
uint32_t off_vm_map_header_links_next = 0;
uint32_t off_vm_object_vo_un1_vou_size = 0;
uint32_t off_vm_object_ref_count = 0;
uint32_t off_vm_named_entry_backing_copy = 0;
uint32_t off_vm_named_entry_size = 0;
uint32_t off_label_l_perpolicy_amfi = 0;
uint32_t off_label_l_perpolicy_sandbox = 0;
uint32_t sizeof_ipc_entry = 0;
uint64_t smr_base = 0;
uint64_t t1sz_boot = 0;
uint64_t VM_MIN_KERNEL_ADDRESS = 0;
uint64_t VM_MAX_KERNEL_ADDRESS = 0;
uint64_t pac_mask = 0;

static int terminus_pac_supported(void) {
    cpu_subtype_t subtype = 0;
    size_t size = sizeof(subtype);
    if (sysctlbyname("hw.cpusubtype", &subtype, &size, NULL, 0) != 0) return 0;
    return subtype == CPU_SUBTYPE_ARM64E;
}

void offsets_init(void) {
    if (!terminus_profile_init(NULL, NULL)) {
        printf("(offs) no signed profile available\n");
        return;
    }
    uint32_t bits = terminus_profile_va_bits();
    smr_base = 2;
    t1sz_boot = (bits > 0 && bits < 64) ? (64 - bits) : 0;
    if (bits == 42) {
        VM_MIN_KERNEL_ADDRESS = 0xfffffe0000000000ULL;
        VM_MAX_KERNEL_ADDRESS = 0xfffffe8000000000ULL;
    } else {
        VM_MIN_KERNEL_ADDRESS = 0xffffffdc00000000ULL;
        VM_MAX_KERNEL_ADDRESS = 0xfffffff000000000ULL;
    }
    if (t1sz_boot > 0 && t1sz_boot < 64) {
        pac_mask = ~((1ULL << (64 - t1sz_boot)) - 1ULL);
    } else {
        pac_mask = 0;
    }
    (void)terminus_pac_supported();
    printf("(offs) initialized from signed profile (va_bits=%u)\n", bits);
}
