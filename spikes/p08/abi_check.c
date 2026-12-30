// P08: checks the constants abi.blood adds beyond what P02 verified.
// Compiling this file is the test.

#include <linux/kvm.h>
#include <signal.h>
#include <stddef.h>

_Static_assert(KVM_SET_SIGNAL_MASK == 0x4004AE8BUL, "KVM_SET_SIGNAL_MASK");
_Static_assert(KVM_GET_REGS == 0x8090AE81UL, "KVM_GET_REGS");
_Static_assert(KVM_CAP_IMMEDIATE_EXIT == 136, "KVM_CAP_IMMEDIATE_EXIT");
_Static_assert(KVM_EXIT_IO == 2, "KVM_EXIT_IO");
_Static_assert(offsetof(struct kvm_run, immediate_exit) == 1, "immediate_exit");
_Static_assert(offsetof(struct kvm_run, exit_reason) == 8, "exit_reason");
_Static_assert(offsetof(struct kvm_signal_mask, sigset) == 4, "kvm_signal_mask.sigset");
_Static_assert(sizeof(sigset_t) == 128, "sigset_t");
_Static_assert(sizeof(struct timespec) == 16, "timespec");
_Static_assert(SIGUSR1 == 10, "SIGUSR1");
_Static_assert(SIG_BLOCK == 0, "SIG_BLOCK");

int main(void) { return 0; }
