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
    case 7: return sizeof(struct kvm_cpuid_entry2);
    case 8: return sizeof(struct kvm_cpuid2);
    case 9: return sizeof(struct kvm_msr_entry);
    case 10: return sizeof(struct kvm_msrs);
    case 11: return sizeof(struct kvm_fpu);
    case 12: return sizeof(struct kvm_lapic_state);
    case 13: return sizeof(struct kvm_pit_config);
    case 14: return sizeof(struct kvm_irq_level);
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
    case 7: return _Alignof(struct kvm_cpuid_entry2);
    case 8: return _Alignof(struct kvm_cpuid2);
    case 9: return _Alignof(struct kvm_msr_entry);
    case 10: return _Alignof(struct kvm_msrs);
    case 11: return _Alignof(struct kvm_fpu);
    case 12: return _Alignof(struct kvm_lapic_state);
    case 13: return _Alignof(struct kvm_pit_config);
    case 14: return _Alignof(struct kvm_irq_level);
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
      KVM_GET_SUPPORTED_CPUID,
      KVM_SET_CPUID2,
      KVM_SET_MSRS,
      KVM_SET_FPU,
      KVM_GET_LAPIC,
      KVM_SET_LAPIC,
      KVM_CREATE_IRQCHIP,
      KVM_CREATE_PIT2,
      KVM_IRQ_LINE,
      KVM_CAP_IRQCHIP,
      KVM_CAP_PIT2,
      KVM_CAP_EXT_CPUID,
      KVM_PIT_SPEAKER_DUMMY,
      KVM_APIC_REG_SIZE,
  };
  if (index >= sizeof(table) / sizeof(table[0])) return UINT64_MAX;
  return table[index];
}

uint32_t abi_constant_count(void) { return 41; }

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

// Entry i of a CPUID table. Each value names both the entry and the field.
static void fill_cpuid_entry(struct kvm_cpuid_entry2 *e, uint32_t i) {
  e->function = 0xE0000000u + i;
  e->index = 0xE1000000u + i;
  e->flags = 0xE2000000u + i;
  e->eax = 0xE3000000u + i;
  e->ebx = 0xE4000000u + i;
  e->ecx = 0xE5000000u + i;
  e->edx = 0xE6000000u + i;
}

// The table's entries are a flexible array in C. The caller's buffer has
// room for `n`.
void abi_fill_cpuid(struct kvm_cpuid2 *c, uint32_t n) {
  c->nent = n;
  for (uint32_t i = 0; i < n; i++) fill_cpuid_entry(&c->entries[i], i);
}

// Returns 1 for a wrong count, or 2 plus the index of the first entry that
// differs.
int abi_check_cpuid(const struct kvm_cpuid2 *c, uint32_t n) {
  if (c->nent != n || c->padding != 0) return 1;
  for (uint32_t i = 0; i < n; i++) {
    struct kvm_cpuid_entry2 want;
    memset(&want, 0, sizeof(want));
    fill_cpuid_entry(&want, i);
    if (memcmp(&c->entries[i], &want, sizeof(want)) != 0) return 2 + (int)i;
  }
  return 0;
}

void abi_fill_msrs(struct kvm_msrs *m, uint32_t n) {
  m->nmsrs = n;
  for (uint32_t i = 0; i < n; i++) {
    m->entries[i].index = 0xF0000000u + i;
    m->entries[i].data = 0xF100000000000000ull + i;
  }
}

int abi_check_msrs(const struct kvm_msrs *m, uint32_t n) {
  if (m->nmsrs != n || m->pad != 0) return 1;
  for (uint32_t i = 0; i < n; i++) {
    if (m->entries[i].index != 0xF0000000u + i) return 2 + (int)i;
    if (m->entries[i].reserved != 0) return 2 + (int)i;
    if (m->entries[i].data != 0xF100000000000000ull + i) return 2 + (int)i;
  }
  return 0;
}

void abi_fill_fpu(struct kvm_fpu *f) {
  for (int i = 0; i < 8; i++)
    for (int j = 0; j < 16; j++) f->fpr[i][j] = (uint8_t)((i * 16 + j) ^ 0x5A);
  f->fcw = 0x1234u;
  f->fsw = 0x5678u;
  f->ftwx = 0x9A;
  f->last_opcode = 0xBCDEu;
  f->last_ip = 0x0102030405060708ull;
  f->last_dp = 0x1112131415161718ull;
  for (int i = 0; i < 16; i++)
    for (int j = 0; j < 16; j++) f->xmm[i][j] = (uint8_t)(i * 16 + j + 1);
  f->mxcsr = 0x21222324u;
}

int abi_check_fpu(const struct kvm_fpu *f) {
  for (int i = 0; i < 8; i++)
    for (int j = 0; j < 16; j++)
      if (f->fpr[i][j] != (uint8_t)((i * 16 + j) ^ 0x5A)) return 1;
  if (f->fcw != 0x1234u) return 2;
  if (f->fsw != 0x5678u) return 3;
  if (f->ftwx != 0x9A) return 4;
  if (f->last_opcode != 0xBCDEu) return 5;
  if (f->last_ip != 0x0102030405060708ull) return 6;
  if (f->last_dp != 0x1112131415161718ull) return 7;
  for (int i = 0; i < 16; i++)
    for (int j = 0; j < 16; j++)
      if (f->xmm[i][j] != (uint8_t)(i * 16 + j + 1)) return 8;
  if (f->mxcsr != 0x21222324u) return 9;
  if (f->pad1 != 0 || f->pad2 != 0) return 10;
  return 0;
}

// Byte i of the local APIC's page holds 7i + 3, cut to a byte.
void abi_fill_lapic(struct kvm_lapic_state *l) {
  for (int i = 0; i < KVM_APIC_REG_SIZE; i++) l->regs[i] = (char)(uint8_t)(i * 7 + 3);
}

int abi_check_lapic(const struct kvm_lapic_state *l) {
  for (int i = 0; i < KVM_APIC_REG_SIZE; i++) {
    if ((uint8_t)l->regs[i] != (uint8_t)(i * 7 + 3)) return 1 + i;
  }
  return 0;
}

int abi_check_pit_config(const struct kvm_pit_config *p) {
  if (p->flags != 0x51525354u) return 1;
  for (int i = 0; i < 15; i++) {
    if (p->pad[i] != 0) return 2;
  }
  return 0;
}

int abi_check_irq_level(const struct kvm_irq_level *l) {
  if (l->irq != 0x31323334u) return 1;
  if (l->level != 0x41424344u) return 2;
  return 0;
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
