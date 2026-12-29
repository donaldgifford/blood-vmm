// P07 reference: the first real guest, written against the kernel header.
// It prints the trace the Blood spike must reproduce.

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/kvm.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

#ifndef P07_BYTE
#define P07_BYTE 0x42
#endif

enum { RAM_LEN = 0x10000, ENTRY = 0x1000, MAX_EXITS = 4 };

static int fail(const char *step) {
  printf("errno=%d step=%s\n", errno, step);
  return 1;
}

int main(void) {
  // mov al, BYTE; out 0xe9, al; hlt
  const uint8_t payload[] = {0xB0, P07_BYTE, 0xE6, 0xE9, 0xF4};

  int kvm = open("/dev/kvm", O_RDWR | O_CLOEXEC);
  if (kvm < 0) return fail("open");
  int api = ioctl(kvm, KVM_GET_API_VERSION, 0);
  if (api < 0) return fail("api");
  int vm = ioctl(kvm, KVM_CREATE_VM, 0);
  if (vm < 0) return fail("create_vm");
  if (ioctl(vm, KVM_SET_TSS_ADDR, 0xFFFBD000UL) < 0) return fail("tss");

  uint8_t *ram = mmap(NULL, RAM_LEN, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  if (ram == MAP_FAILED) return fail("mmap_ram");
  memcpy(ram + ENTRY, payload, sizeof(payload));
  struct kvm_userspace_memory_region slot = {
      .slot = 0, .flags = 0, .guest_phys_addr = 0, .memory_size = RAM_LEN, .userspace_addr = (uint64_t)ram};
  if (ioctl(vm, KVM_SET_USER_MEMORY_REGION, &slot) < 0) return fail("slot");

  int vcpu = ioctl(vm, KVM_CREATE_VCPU, 0);
  if (vcpu < 0) return fail("create_vcpu");
  int run_len = ioctl(kvm, KVM_GET_VCPU_MMAP_SIZE, 0);
  if (run_len < 0) return fail("mmap_size");
  struct kvm_run *run = mmap(NULL, (size_t)run_len, PROT_READ | PROT_WRITE, MAP_SHARED, vcpu, 0);
  if (run == MAP_FAILED) return fail("mmap_run");

  struct kvm_sregs sregs;
  if (ioctl(vcpu, KVM_GET_SREGS, &sregs) < 0) return fail("get_sregs");
  sregs.cs.base = 0;
  sregs.cs.selector = 0;
  int real_mode = (sregs.cr0 & 1) == 0;
  if (ioctl(vcpu, KVM_SET_SREGS, &sregs) < 0) return fail("set_sregs");
  struct kvm_regs regs;
  memset(&regs, 0, sizeof(regs));
  regs.rip = ENTRY;
  regs.rflags = 2;
  if (ioctl(vcpu, KVM_SET_REGS, &regs) < 0) return fail("set_regs");

  printf("api=%d\nrun_len=%d\nreal_mode=%d\n", api, run_len, real_mode);

  int done = 0;
  for (int i = 0; i < MAX_EXITS && !done; i++) {
    if (ioctl(vcpu, KVM_RUN, 0) < 0) {
      if (errno != EINTR) return fail("run");
      printf("exit=interrupted\n");
      done = 1;
      break;
    }
    switch (run->exit_reason) {
    case KVM_EXIT_IO:
      if (run->io.direction == KVM_EXIT_IO_OUT) {
        const uint8_t *data = (const uint8_t *)run + run->io.data_offset;
        size_t size = (size_t)run->io.size * run->io.count;
        printf("exit=io_out port=%u width=%u count=%u data=", run->io.port, run->io.size, run->io.count);
        for (size_t b = 0; b < size; b++) printf("%s%u", b ? " " : "", data[b]);
        printf("\n");
      } else {
        printf("exit=io_in port=%u width=%u count=%u\n", run->io.port, run->io.size, run->io.count);
        done = 1;
      }
      break;
    case KVM_EXIT_HLT:
      printf("exit=hlt\n");
      done = 1;
      break;
    case KVM_EXIT_SHUTDOWN:
      printf("exit=shutdown\n");
      done = 1;
      break;
    case KVM_EXIT_FAIL_ENTRY:
      printf("exit=fail_entry reason=%llu cpu=%u\n",
             (unsigned long long)run->fail_entry.hardware_entry_failure_reason, run->fail_entry.cpu);
      done = 1;
      break;
    default:
      printf("exit=unknown reason=%u\n", run->exit_reason);
      done = 1;
      break;
    }
  }
  if (!done) printf("exit=limit\n");

  // DESIGN-0001 order: run mapping and vCPU, slot, VM, RAM, KVM.
  if (munmap(run, (size_t)run_len) < 0) return fail("munmap_run");
  if (close(vcpu) < 0) return fail("close_vcpu");
  slot.memory_size = 0;
  slot.userspace_addr = 0;
  if (ioctl(vm, KVM_SET_USER_MEMORY_REGION, &slot) < 0) return fail("remove_slot");
  if (close(vm) < 0) return fail("close_vm");
  if (munmap(ram, RAM_LEN) < 0) return fail("munmap_ram");
  if (close(kvm) < 0) return fail("close_kvm");
  printf("teardown=ok\n");
  return 0;
}
