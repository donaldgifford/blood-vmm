// Why a vCPU must borrow its VM.
//
// The kernel keeps a VM and its slots for as long as one of the VM's vCPU
// descriptors is open. This program closes the VM descriptor, unmaps the
// guest's RAM with the slot still installed, maps other memory at the same
// address, and runs the vCPU. The guest reads the other memory.
//
// `kvm.Vcpu` borrows `kvm.Vm`, so Blood code cannot close the VM first.
// tests/refused/kvm/close_vm_while_vcpu_lives.blood checks that. This file
// checks that the kernel still behaves in the way that makes it matter.
//
// Prints "guest_read=0x99" when the guest read the other memory.
#define _GNU_SOURCE
#include <fcntl.h>
#include <linux/kvm.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

int main(void) {
  int kvm = open("/dev/kvm", O_RDWR | O_CLOEXEC);
  if (kvm < 0) { perror("open /dev/kvm"); return 2; }
  int vm = ioctl(kvm, KVM_CREATE_VM, 0);
  if (vm < 0) { perror("KVM_CREATE_VM"); return 2; }
  ioctl(vm, KVM_SET_TSS_ADDR, 0xfffbd000ul);
  unsigned char *ram = mmap(NULL, 0x4000, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  // mov al, [0x2000]; out 0xE9, al; hlt
  unsigned char code[] = {0xA0, 0x00, 0x20, 0xE6, 0xE9, 0xF4};
  memcpy(ram + 0x1000, code, sizeof code);
  ram[0x2000] = 0x11;
  struct kvm_userspace_memory_region slot = {.slot = 0, .guest_phys_addr = 0, .memory_size = 0x4000, .userspace_addr = (unsigned long)ram};
  ioctl(vm, KVM_SET_USER_MEMORY_REGION, &slot);
  int vcpu = ioctl(vm, KVM_CREATE_VCPU, 0);
  int len = ioctl(kvm, KVM_GET_VCPU_MMAP_SIZE, 0);
  if (vcpu < 0 || len <= 0) { perror("vcpu"); return 2; }
  struct kvm_run *run = mmap(NULL, len, PROT_READ | PROT_WRITE, MAP_SHARED, vcpu, 0);
  if (ram == MAP_FAILED || run == MAP_FAILED) { perror("mmap"); return 2; }
  struct kvm_sregs sregs;
  ioctl(vcpu, KVM_GET_SREGS, &sregs);
  sregs.cs.base = 0; sregs.cs.selector = 0;
  ioctl(vcpu, KVM_SET_SREGS, &sregs);
  struct kvm_regs regs; memset(&regs, 0, sizeof regs);
  regs.rip = 0x1000; regs.rflags = 2;
  ioctl(vcpu, KVM_SET_REGS, &regs);

  printf("close_vm=%d\n", close(vm));
  // Replace the guest's RAM with a different host mapping at the same address.
  munmap(ram, 0x4000);
  unsigned char *other = mmap(ram, 0x4000, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
  printf("same_address=%d\n", other == ram);
  memcpy(other + 0x1000, code, sizeof code);
  other[0x2000] = 0x99;  // host data the guest was never given

  int r = ioctl(vcpu, KVM_RUN, 0);
  printf("run=%d exit=%u", r, run->exit_reason);
  if (run->exit_reason == KVM_EXIT_IO) printf(" guest_read=0x%02x", *((unsigned char *)run + run->io.data_offset));
  printf("\n");
  return 0;
}
