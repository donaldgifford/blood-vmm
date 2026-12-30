// KVM ABI oracle. Compiled against the real Linux UAPI headers, so
// every size, offset and request number below is the kernel's. Never linked
// into a package.
//
// fill_* writes a distinct value into each tracked field of the real C
// structure. check_* returns 0 when a structure populated elsewhere holds the
// same values, otherwise the 1-based index of the first field that differs.

#include <linux/kvm.h>
#include <stdint.h>
#include <stddef.h>
#include <string.h>

uint64_t abi_sizeof(uint32_t which) {
  switch (which) {
    case 0: return sizeof(struct kvm_userspace_memory_region);
    case 1: return sizeof(struct kvm_regs);
    case 2: return sizeof(struct kvm_segment);
    case 3: return sizeof(struct kvm_dtable);
    case 4: return sizeof(struct kvm_sregs);
    case 5: return sizeof(struct kvm_run);
    case 6: return sizeof(struct kvm_signal_mask);
    default: return 0;
  }
}

uint64_t abi_alignof(uint32_t which) {
  switch (which) {
    case 0: return _Alignof(struct kvm_userspace_memory_region);
    case 1: return _Alignof(struct kvm_regs);
    case 2: return _Alignof(struct kvm_segment);
    case 3: return _Alignof(struct kvm_dtable);
    case 4: return _Alignof(struct kvm_sregs);
    case 5: return _Alignof(struct kvm_run);
    case 6: return _Alignof(struct kvm_signal_mask);
    default: return 0;
  }
}

// Request numbers, capability IDs and exit reasons, in the order lib.blood
// lists them. The C compiler evaluates the ioctl macros.
uint64_t abi_constant(uint32_t index) {
  static const uint64_t table[] = {
      KVM_GET_API_VERSION,
      KVM_CREATE_VM,
      KVM_CHECK_EXTENSION,
      KVM_GET_VCPU_MMAP_SIZE,
      KVM_CREATE_VCPU,
      KVM_SET_USER_MEMORY_REGION,
      KVM_SET_TSS_ADDR,
      KVM_SET_IDENTITY_MAP_ADDR,
      KVM_RUN,
      KVM_GET_REGS,
      KVM_SET_REGS,
      KVM_GET_SREGS,
      KVM_SET_SREGS,
      KVM_SET_SIGNAL_MASK,
      KVM_CAP_USER_MEMORY,
      KVM_CAP_NR_VCPUS,
      KVM_CAP_IMMEDIATE_EXIT,
      KVM_EXIT_UNKNOWN,
      KVM_EXIT_IO,
      KVM_EXIT_HLT,
      KVM_EXIT_MMIO,
      KVM_EXIT_SHUTDOWN,
      KVM_EXIT_FAIL_ENTRY,
      KVM_EXIT_INTR,
      KVM_EXIT_INTERNAL_ERROR,
      KVM_EXIT_IO_IN,
      KVM_EXIT_IO_OUT,
  };
  if (index >= sizeof(table) / sizeof(table[0])) return UINT64_MAX;
  return table[index];
}

uint32_t abi_constant_count(void) { return 27; }

void abi_fill_region(struct kvm_userspace_memory_region *r) {
  r->slot = 0x01020304u;
  r->flags = 0x11121314u;
  r->guest_phys_addr = 0x2122232425262728ull;
  r->memory_size = 0x3132333435363738ull;
  r->userspace_addr = 0x4142434445464748ull;
}

int abi_check_region(const struct kvm_userspace_memory_region *r) {
  if (r->slot != 0x01020304u) return 1;
  if (r->flags != 0x11121314u) return 2;
  if (r->guest_phys_addr != 0x2122232425262728ull) return 3;
  if (r->memory_size != 0x3132333435363738ull) return 4;
  if (r->userspace_addr != 0x4142434445464748ull) return 5;
  return 0;
}

// The 18 general registers are consecutive 64-bit fields. Field i holds
// 0x5000 + i, which pins every offset.
void abi_fill_regs(struct kvm_regs *r) {
  uint64_t *f[] = {&r->rax, &r->rbx, &r->rcx, &r->rdx, &r->rsi, &r->rdi,
                   &r->rsp, &r->rbp, &r->r8,  &r->r9,  &r->r10, &r->r11,
                   &r->r12, &r->r13, &r->r14, &r->r15, &r->rip, &r->rflags};
  for (int i = 0; i < 18; i++) *f[i] = 0x5000u + (uint64_t)i;
}

int abi_check_regs(const struct kvm_regs *r) {
  const uint64_t f[] = {r->rax, r->rbx, r->rcx, r->rdx, r->rsi, r->rdi,
                        r->rsp, r->rbp, r->r8,  r->r9,  r->r10, r->r11,
                        r->r12, r->r13, r->r14, r->r15, r->rip, r->rflags};
  for (int i = 0; i < 18; i++) {
    if (f[i] != 0x5000u + (uint64_t)i) return i + 1;
  }
  return 0;
}

static void fill_segment(struct kvm_segment *s, uint8_t tag) {
  s->base = 0x6000000000000000ull + tag;
  s->limit = 0x61000000u + tag;
  s->selector = (uint16_t)(0x6200u + tag);
  s->type = (uint8_t)(0x10u + tag);
  s->present = (uint8_t)(0x20u + tag);
  s->dpl = (uint8_t)(0x30u + tag);
  s->db = (uint8_t)(0x40u + tag);
  s->s = (uint8_t)(0x50u + tag);
  s->l = (uint8_t)(0x60u + tag);
  s->g = (uint8_t)(0x70u + tag);
  s->avl = (uint8_t)(0x80u + tag);
  s->unusable = (uint8_t)(0x90u + tag);
}

static int check_segment(const struct kvm_segment *s, uint8_t tag) {
  return s->base == 0x6000000000000000ull + tag &&
         s->limit == 0x61000000u + tag &&
         s->selector == (uint16_t)(0x6200u + tag) &&
         s->type == (uint8_t)(0x10u + tag) &&
         s->present == (uint8_t)(0x20u + tag) &&
         s->dpl == (uint8_t)(0x30u + tag) && s->db == (uint8_t)(0x40u + tag) &&
         s->s == (uint8_t)(0x50u + tag) && s->l == (uint8_t)(0x60u + tag) &&
         s->g == (uint8_t)(0x70u + tag) && s->avl == (uint8_t)(0x80u + tag) &&
         s->unusable == (uint8_t)(0x90u + tag);
}

void abi_fill_sregs(struct kvm_sregs *r) {
  struct kvm_segment *seg[] = {&r->cs, &r->ds, &r->es, &r->fs,
                               &r->gs, &r->ss, &r->tr, &r->ldt};
  for (int i = 0; i < 8; i++) fill_segment(seg[i], (uint8_t)i);
  r->gdt.base = 0x7100000000000001ull;
  r->gdt.limit = 0x7102u;
  r->idt.base = 0x7200000000000001ull;
  r->idt.limit = 0x7202u;
  r->cr0 = 0x8000000000000000ull;
  r->cr2 = 0x8000000000000002ull;
  r->cr3 = 0x8000000000000003ull;
  r->cr4 = 0x8000000000000004ull;
  r->cr8 = 0x8000000000000008ull;
  r->efer = 0x80000000000000EFull;
  r->apic_base = 0x80000000000000ABull;
  for (int i = 0; i < 4; i++) r->interrupt_bitmap[i] = 0x9000u + (uint64_t)i;
}

int abi_check_sregs(const struct kvm_sregs *r) {
  const struct kvm_segment *seg[] = {&r->cs, &r->ds, &r->es, &r->fs,
                                     &r->gs, &r->ss, &r->tr, &r->ldt};
  for (int i = 0; i < 8; i++) {
    if (!check_segment(seg[i], (uint8_t)i)) return i + 1;
  }
  if (r->gdt.base != 0x7100000000000001ull || r->gdt.limit != 0x7102u) return 9;
  if (r->idt.base != 0x7200000000000001ull || r->idt.limit != 0x7202u) return 10;
  if (r->cr0 != 0x8000000000000000ull) return 11;
  if (r->cr2 != 0x8000000000000002ull) return 12;
  if (r->cr3 != 0x8000000000000003ull) return 13;
  if (r->cr4 != 0x8000000000000004ull) return 14;
  if (r->cr8 != 0x8000000000000008ull) return 15;
  if (r->efer != 0x80000000000000EFull) return 16;
  if (r->apic_base != 0x80000000000000ABull) return 17;
  for (int i = 0; i < 4; i++) {
    if (r->interrupt_bitmap[i] != 0x9000u + (uint64_t)i) return 18 + i;
  }
  return 0;
}

static void fill_run_header(struct kvm_run *r) {
  r->request_interrupt_window = 0xA1;
  r->immediate_exit = 0xA2;
  r->exit_reason = 0xA3A4A5A6u;
  r->ready_for_interrupt_injection = 0xA7;
  r->if_flag = 0xA8;
  r->flags = 0xA9AAu;
  r->cr8 = 0xB000000000000008ull;
  r->apic_base = 0xB0000000000000ABull;
  r->kvm_valid_regs = 0xB100000000000001ull;
  r->kvm_dirty_regs = 0xB200000000000002ull;
}

static int check_run_header(const struct kvm_run *r) {
  if (r->request_interrupt_window != 0xA1) return 1;
  if (r->immediate_exit != 0xA2) return 2;
  if (r->exit_reason != 0xA3A4A5A6u) return 3;
  if (r->ready_for_interrupt_injection != 0xA7) return 4;
  if (r->if_flag != 0xA8) return 5;
  if (r->flags != 0xA9AAu) return 6;
  if (r->cr8 != 0xB000000000000008ull) return 7;
  if (r->apic_base != 0xB0000000000000ABull) return 8;
  if (r->kvm_valid_regs != 0xB100000000000001ull) return 9;
  if (r->kvm_dirty_regs != 0xB200000000000002ull) return 10;
  return 0;
}

void abi_fill_run_io(struct kvm_run *r) {
  fill_run_header(r);
  r->io.direction = KVM_EXIT_IO_OUT;
  r->io.size = 4;
  r->io.port = 0xE9E8u;
  r->io.count = 0xC1C2C3C4u;
  r->io.data_offset = 0xC500000000001000ull;
}

int abi_check_run_io(const struct kvm_run *r) {
  int h = check_run_header(r);
  if (h) return h;
  if (r->io.direction != KVM_EXIT_IO_OUT) return 11;
  if (r->io.size != 4) return 12;
  if (r->io.port != 0xE9E8u) return 13;
  if (r->io.count != 0xC1C2C3C4u) return 14;
  if (r->io.data_offset != 0xC500000000001000ull) return 15;
  return 0;
}

void abi_fill_run_mmio(struct kvm_run *r) {
  fill_run_header(r);
  r->mmio.phys_addr = 0xD000000000000100ull;
  for (int i = 0; i < 8; i++) r->mmio.data[i] = (uint8_t)(0xD1 + i);
  r->mmio.len = 0xD9DADBDCu;
  r->mmio.is_write = 0xDD;
}

int abi_check_run_mmio(const struct kvm_run *r) {
  int h = check_run_header(r);
  if (h) return h;
  if (r->mmio.phys_addr != 0xD000000000000100ull) return 11;
  for (int i = 0; i < 8; i++) {
    if (r->mmio.data[i] != (uint8_t)(0xD1 + i)) return 12;
  }
  if (r->mmio.len != 0xD9DADBDCu) return 13;
  if (r->mmio.is_write != 0xDD) return 14;
  return 0;
}

// Returns 0 when every byte of a segment built in Blood is zero, padding
// included. A non-zero byte would be uninitialized padding reaching C.
int abi_segment_nonzero_bytes(const struct kvm_segment *s) {
  const uint8_t *p = (const uint8_t *)s;
  int n = 0;
  for (size_t i = 0; i < sizeof(*s); i++) n += p[i] != 0;
  return n;
}

uint64_t abi_signal_mask_sigset_offset(void) { return offsetof(struct kvm_signal_mask, sigset); }

int abi_api_version(void) { return KVM_API_VERSION; }

// Offsets in the run page, in the order lib.blood lists them.
uint64_t abi_offset(uint32_t index) {
  static const uint64_t table[] = {
      offsetof(struct kvm_run, immediate_exit),
      offsetof(struct kvm_run, exit_reason),
      offsetof(struct kvm_run, io),
      offsetof(struct kvm_run, kvm_valid_regs),
      offsetof(struct kvm_run, io.direction),
      offsetof(struct kvm_run, io.size),
      offsetof(struct kvm_run, io.port),
      offsetof(struct kvm_run, io.count),
      offsetof(struct kvm_run, io.data_offset),
      offsetof(struct kvm_run, mmio.phys_addr),
      offsetof(struct kvm_run, mmio.data),
      offsetof(struct kvm_run, mmio.len),
      offsetof(struct kvm_run, mmio.is_write),
      offsetof(struct kvm_run, fail_entry.hardware_entry_failure_reason),
      offsetof(struct kvm_run, fail_entry.cpu),
      offsetof(struct kvm_run, internal.suberror),
  };
  if (index >= sizeof(table) / sizeof(table[0])) return UINT64_MAX;
  return table[index];
}

uint32_t abi_offset_count(void) { return 16; }
