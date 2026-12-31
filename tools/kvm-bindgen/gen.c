// Prints the Blood declarations of pkg/kvm_bindings for x86_64.
//
// This file is the allowlist: every constant, offset and structure that the
// package exports is named in main() below. The values come from the Linux
// UAPI headers through the C compiler, which evaluates each ioctl macro,
// sizeof and offsetof. A structure's fields are written here with their
// Blood types, and the program refuses to print anything when a field's
// offset, size or signedness, or a structure's size or alignment, is not
// what the Blood declaration would lay out.
//
// To export something new, add a line here and run tools/kvm-bindgen/run.sh.
// Never edit the generated file.

#include <linux/kvm.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// ─── Types ──────────────────────────────────────────────────────────

struct type {
  const char *name;
  size_t size;
  size_t align;
  int is_signed;  // 1, 0, or -1 for a structure
};

static struct type types[64] = {
    {"u8", 1, 1, 0},  {"u16", 2, 2, 0}, {"u32", 4, 4, 0}, {"u64", 8, 8, 0},
    {"i8", 1, 1, 1},  {"i16", 2, 2, 1}, {"i32", 4, 4, 1}, {"i64", 8, 8, 1},
};
static size_t type_count = 8;

static char out[1 << 17];
static size_t out_len;

__attribute__((format(printf, 1, 2))) static void emit(const char *fmt, ...) {
  __builtin_va_list args;
  __builtin_va_start(args, fmt);
  int n = vsnprintf(out + out_len, sizeof out - out_len, fmt, args);
  __builtin_va_end(args);
  if (n < 0 || (size_t)n >= sizeof out - out_len) {
    fprintf(stderr, "kvm-bindgen: output buffer too small\n");
    exit(2);
  }
  out_len += (size_t)n;
}

__attribute__((format(printf, 1, 2), noreturn)) static void die(const char *fmt, ...) {
  __builtin_va_list args;
  __builtin_va_start(args, fmt);
  fprintf(stderr, "kvm-bindgen: ");
  vfprintf(stderr, fmt, args);
  fprintf(stderr, "\n");
  __builtin_va_end(args);
  exit(1);
}

static const struct type *find(const char *name) {
  for (size_t i = 0; i < type_count; i++) {
    if (strcmp(types[i].name, name) == 0) return &types[i];
  }
  die("type %s is used before it is declared", name);
}

static size_t align_up(size_t n, size_t align) { return (n + align - 1) / align * align; }

// ─── Structures ─────────────────────────────────────────────────────

static struct {
  const char *name;
  int is_union;
  size_t next;       // where the next field of a struct would start
  size_t widest;     // the largest member of a union
  size_t align;
} cur;

static void begin(const char *doc, const char *name, int is_union) {
  cur.name = name;
  cur.is_union = is_union;
  cur.next = 0;
  cur.widest = 0;
  cur.align = 1;
  emit("\n");
  if (doc[0] != 0) emit("%s\n", doc);
  emit("@repr(C%s) @derive(Copy)\npub struct %s {\n", is_union ? ", union" : "", name);
}

// One field. `count` is 0 for a scalar or a structure, and the length for
// an array. `c_offset`, `c_size` and `c_signed` are what the C compiler
// says about the member this field stands for.
static void field(const char *name, const char *type, size_t count, size_t c_offset, size_t c_size, int c_signed) {
  const struct type *t = find(type);
  size_t size = t->size * (count == 0 ? 1 : count);
  size_t offset = cur.is_union ? 0 : align_up(cur.next, t->align);
  if (offset != c_offset) die("%s.%s: Blood puts it at offset %zu, C has it at %zu", cur.name, name, offset, c_offset);
  if (size != c_size) die("%s.%s: Blood makes it %zu bytes, C has %zu", cur.name, name, size, c_size);
  if (t->is_signed >= 0 && c_signed >= 0 && t->is_signed != c_signed) {
    die("%s.%s: %s is %s, the C member is not", cur.name, name, type, t->is_signed ? "signed" : "unsigned");
  }
  cur.next = offset + size;
  if (size > cur.widest) cur.widest = size;
  if (t->align > cur.align) cur.align = t->align;
  if (count == 0) {
    emit("    pub %s: %s\n", name, type);
  } else {
    emit("    pub %s: [%s; %zu]\n", name, type, count);
  }
}

static void end(size_t c_size, size_t c_align) {
  size_t size = align_up(cur.is_union ? cur.widest : cur.next, cur.align);
  if (size != c_size) die("%s: Blood makes it %zu bytes, C has %zu", cur.name, size, c_size);
  if (cur.align != c_align) die("%s: Blood aligns it to %zu, C to %zu", cur.name, cur.align, c_align);
  if (type_count == sizeof types / sizeof types[0]) die("too many structures");
  types[type_count++] = (struct type){cur.name, size, cur.align, -1};
  emit("}\n");
}

#define MEMBER(c, m) (((c *)0)->m)
#define IS_SIGNED(expr) (((__typeof__(expr))-1) < 0)

// A scalar field that stands for member `m` of C type `c`.
#define F(name, type, c, m) field(name, type, 0, offsetof(c, m), sizeof(MEMBER(c, m)), IS_SIGNED(MEMBER(c, m)))
// An array field.
#define A(name, type, count, c, m) field(name, type, count, offsetof(c, m), sizeof(MEMBER(c, m)), IS_SIGNED(MEMBER(c, m)[0]))
// A field that is a structure declared above.
#define S(name, type, c, m) field(name, type, 0, offsetof(c, m), sizeof(MEMBER(c, m)), -1)
// A byte array over a member whose own type is not exported.
#define OPAQUE(name, count, c, m) field(name, "u8", count, offsetof(c, m), sizeof(MEMBER(c, m)), -1)
#define END(c) end(sizeof(c), _Alignof(c))

// The last field of a structure that C ends with a flexible array member
// `m`: Blood has no such thing, so the field is an array of `count`
// elements, which is as many as one request may carry here.
#define FLEX(name, type, count, c, m) field(name, type, count, offsetof(c, m), (count) * sizeof(MEMBER(c, m)[0]), -1)
#define END_FLEX(count, c, m) end(offsetof(c, m) + (count) * sizeof(MEMBER(c, m)[0]), _Alignof(c))

// How many entries the two variable-length requests carry.
#define CPUID_ENTRIES 256
#define MSR_ENTRIES 16

// ─── Constants ──────────────────────────────────────────────────────

static void section(const char *comment) { emit("\n%s\n", comment); }

#define REQUEST(name) emit("pub const %s: u64 = 0x%lX\n", #name, (unsigned long)(name))
#define CONST(name, type) emit("pub const %s: %s = %lu\n", #name, type, (unsigned long)(name))
#define OFFSET(name, c, m) emit("pub const %s: u64 = %zu\n", name, offsetof(c, m))

int main(void) {
  emit("namespace kvm_bindings.x86_64\n\n");
  emit("// Generated by tools/kvm-bindgen from the Linux UAPI headers. Do not edit.\n");
  emit("// The allowlist is tools/kvm-bindgen/gen.c. Regenerate with `just kvm-bindings`.\n");
  emit("// The inputs of the committed copy are listed in manifest.txt beside this file.\n");

  emit("\n/// The API version this subset is written for. `KVM_GET_API_VERSION`\n");
  emit("/// returns it on every kernel since 2.6.22.\n");
  emit("pub const KVM_API_VERSION: i32 = %d\n", KVM_API_VERSION);

  section("// Requests.");
  REQUEST(KVM_GET_API_VERSION);
  REQUEST(KVM_CREATE_VM);
  REQUEST(KVM_CHECK_EXTENSION);
  REQUEST(KVM_GET_VCPU_MMAP_SIZE);
  REQUEST(KVM_CREATE_VCPU);
  REQUEST(KVM_SET_USER_MEMORY_REGION);
  REQUEST(KVM_SET_TSS_ADDR);
  REQUEST(KVM_SET_IDENTITY_MAP_ADDR);
  REQUEST(KVM_RUN);
  REQUEST(KVM_GET_REGS);
  REQUEST(KVM_SET_REGS);
  REQUEST(KVM_GET_SREGS);
  REQUEST(KVM_SET_SREGS);
  REQUEST(KVM_SET_SIGNAL_MASK);
  REQUEST(KVM_GET_SUPPORTED_CPUID);
  REQUEST(KVM_SET_CPUID2);
  REQUEST(KVM_SET_MSRS);
  REQUEST(KVM_SET_FPU);
  REQUEST(KVM_GET_LAPIC);
  REQUEST(KVM_SET_LAPIC);
  REQUEST(KVM_CREATE_IRQCHIP);
  REQUEST(KVM_CREATE_PIT2);
  REQUEST(KVM_IRQ_LINE);

  section("// Capability IDs, for `KVM_CHECK_EXTENSION`.");
  CONST(KVM_CAP_USER_MEMORY, "u64");
  CONST(KVM_CAP_NR_VCPUS, "u64");
  CONST(KVM_CAP_IMMEDIATE_EXIT, "u64");
  CONST(KVM_CAP_IRQCHIP, "u64");
  CONST(KVM_CAP_PIT2, "u64");
  CONST(KVM_CAP_EXT_CPUID, "u64");

  section("// Flags and sizes.");
  CONST(KVM_PIT_SPEAKER_DUMMY, "u32");
  CONST(KVM_APIC_REG_SIZE, "u64");
  emit("/// How many entries a `Cpuid` holds.\n");
  emit("pub const CPUID_ENTRIES: u64 = %d\n", CPUID_ENTRIES);
  emit("/// How many entries an `Msrs` holds.\n");
  emit("pub const MSR_ENTRIES: u64 = %d\n", MSR_ENTRIES);

  section("// Exit reasons, in `Run.exit_reason`.");
  CONST(KVM_EXIT_UNKNOWN, "u32");
  CONST(KVM_EXIT_IO, "u32");
  CONST(KVM_EXIT_HLT, "u32");
  CONST(KVM_EXIT_MMIO, "u32");
  CONST(KVM_EXIT_SHUTDOWN, "u32");
  CONST(KVM_EXIT_FAIL_ENTRY, "u32");
  CONST(KVM_EXIT_INTR, "u32");
  CONST(KVM_EXIT_INTERNAL_ERROR, "u32");

  section("// Directions, in `ExitIo.direction`.");
  CONST(KVM_EXIT_IO_IN, "u8");
  CONST(KVM_EXIT_IO_OUT, "u8");

  section("// Byte offsets in the run page, for code that reads it without a `Run` value.");
  OFFSET("RUN_IMMEDIATE_EXIT", struct kvm_run, immediate_exit);
  OFFSET("RUN_EXIT_REASON", struct kvm_run, exit_reason);
  OFFSET("RUN_EXIT", struct kvm_run, io);
  emit("pub const RUN_EXIT_END: u64 = %zu\n", offsetof(struct kvm_run, io) + sizeof(MEMBER(struct kvm_run, padding)));
  OFFSET("RUN_IO_DIRECTION", struct kvm_run, io.direction);
  OFFSET("RUN_IO_SIZE", struct kvm_run, io.size);
  OFFSET("RUN_IO_PORT", struct kvm_run, io.port);
  OFFSET("RUN_IO_COUNT", struct kvm_run, io.count);
  OFFSET("RUN_IO_DATA_OFFSET", struct kvm_run, io.data_offset);
  OFFSET("RUN_MMIO_PHYS_ADDR", struct kvm_run, mmio.phys_addr);
  OFFSET("RUN_MMIO_DATA", struct kvm_run, mmio.data);
  OFFSET("RUN_MMIO_LEN", struct kvm_run, mmio.len);
  OFFSET("RUN_MMIO_IS_WRITE", struct kvm_run, mmio.is_write);
  OFFSET("RUN_FAIL_REASON", struct kvm_run, fail_entry.hardware_entry_failure_reason);
  OFFSET("RUN_FAIL_CPU", struct kvm_run, fail_entry.cpu);
  OFFSET("RUN_INTERNAL_SUBERROR", struct kvm_run, internal.suberror);

  begin("", "MemoryRegion", 0);
  F("slot", "u32", struct kvm_userspace_memory_region, slot);
  F("flags", "u32", struct kvm_userspace_memory_region, flags);
  F("guest_phys_addr", "u64", struct kvm_userspace_memory_region, guest_phys_addr);
  F("memory_size", "u64", struct kvm_userspace_memory_region, memory_size);
  F("userspace_addr", "u64", struct kvm_userspace_memory_region, userspace_addr);
  END(struct kvm_userspace_memory_region);

  begin("", "Regs", 0);
  F("rax", "u64", struct kvm_regs, rax);
  F("rbx", "u64", struct kvm_regs, rbx);
  F("rcx", "u64", struct kvm_regs, rcx);
  F("rdx", "u64", struct kvm_regs, rdx);
  F("rsi", "u64", struct kvm_regs, rsi);
  F("rdi", "u64", struct kvm_regs, rdi);
  F("rsp", "u64", struct kvm_regs, rsp);
  F("rbp", "u64", struct kvm_regs, rbp);
  F("r8", "u64", struct kvm_regs, r8);
  F("r9", "u64", struct kvm_regs, r9);
  F("r10", "u64", struct kvm_regs, r10);
  F("r11", "u64", struct kvm_regs, r11);
  F("r12", "u64", struct kvm_regs, r12);
  F("r13", "u64", struct kvm_regs, r13);
  F("r14", "u64", struct kvm_regs, r14);
  F("r15", "u64", struct kvm_regs, r15);
  F("rip", "u64", struct kvm_regs, rip);
  F("rflags", "u64", struct kvm_regs, rflags);
  END(struct kvm_regs);

#ifdef PLANT_MISMATCH
  // The gate builds with this to prove a wrong field stops the generator.
  begin("", "Segment", 0);
  F("base", "u64", struct kvm_segment, base);
  F("limit", "u16", struct kvm_segment, limit);
  END(struct kvm_segment);
#else
  begin("/// `struct kvm_segment`. `kind` is the member C calls `type`.", "Segment", 0);
  F("base", "u64", struct kvm_segment, base);
  F("limit", "u32", struct kvm_segment, limit);
  F("selector", "u16", struct kvm_segment, selector);
  F("kind", "u8", struct kvm_segment, type);
  F("present", "u8", struct kvm_segment, present);
  F("dpl", "u8", struct kvm_segment, dpl);
  F("db", "u8", struct kvm_segment, db);
  F("s", "u8", struct kvm_segment, s);
  F("l", "u8", struct kvm_segment, l);
  F("g", "u8", struct kvm_segment, g);
  F("avl", "u8", struct kvm_segment, avl);
  F("unusable", "u8", struct kvm_segment, unusable);
  F("padding", "u8", struct kvm_segment, padding);
  END(struct kvm_segment);
#endif

  begin("", "DescriptorTable", 0);
  F("base", "u64", struct kvm_dtable, base);
  F("limit", "u16", struct kvm_dtable, limit);
  A("padding", "u16", 3, struct kvm_dtable, padding);
  END(struct kvm_dtable);

  begin("", "Sregs", 0);
  S("cs", "Segment", struct kvm_sregs, cs);
  S("ds", "Segment", struct kvm_sregs, ds);
  S("es", "Segment", struct kvm_sregs, es);
  S("fs", "Segment", struct kvm_sregs, fs);
  S("gs", "Segment", struct kvm_sregs, gs);
  S("ss", "Segment", struct kvm_sregs, ss);
  S("tr", "Segment", struct kvm_sregs, tr);
  S("ldt", "Segment", struct kvm_sregs, ldt);
  S("gdt", "DescriptorTable", struct kvm_sregs, gdt);
  S("idt", "DescriptorTable", struct kvm_sregs, idt);
  F("cr0", "u64", struct kvm_sregs, cr0);
  F("cr2", "u64", struct kvm_sregs, cr2);
  F("cr3", "u64", struct kvm_sregs, cr3);
  F("cr4", "u64", struct kvm_sregs, cr4);
  F("cr8", "u64", struct kvm_sregs, cr8);
  F("efer", "u64", struct kvm_sregs, efer);
  F("apic_base", "u64", struct kvm_sregs, apic_base);
  A("interrupt_bitmap", "u64", 4, struct kvm_sregs, interrupt_bitmap);
  END(struct kvm_sregs);

  // The arms of the exit union are anonymous structures in C, so each is
  // measured through the member of `struct kvm_run` that holds it.
  begin("", "ExitIo", 0);
  field("direction", "u8", 0, offsetof(struct kvm_run, io.direction) - offsetof(struct kvm_run, io), sizeof(MEMBER(struct kvm_run, io.direction)), IS_SIGNED(MEMBER(struct kvm_run, io.direction)));
  field("size", "u8", 0, offsetof(struct kvm_run, io.size) - offsetof(struct kvm_run, io), sizeof(MEMBER(struct kvm_run, io.size)), IS_SIGNED(MEMBER(struct kvm_run, io.size)));
  field("port", "u16", 0, offsetof(struct kvm_run, io.port) - offsetof(struct kvm_run, io), sizeof(MEMBER(struct kvm_run, io.port)), IS_SIGNED(MEMBER(struct kvm_run, io.port)));
  field("count", "u32", 0, offsetof(struct kvm_run, io.count) - offsetof(struct kvm_run, io), sizeof(MEMBER(struct kvm_run, io.count)), IS_SIGNED(MEMBER(struct kvm_run, io.count)));
  field("data_offset", "u64", 0, offsetof(struct kvm_run, io.data_offset) - offsetof(struct kvm_run, io), sizeof(MEMBER(struct kvm_run, io.data_offset)), IS_SIGNED(MEMBER(struct kvm_run, io.data_offset)));
  end(sizeof(MEMBER(struct kvm_run, io)), _Alignof(__typeof__(MEMBER(struct kvm_run, io))));

  begin("", "ExitMmio", 0);
  field("phys_addr", "u64", 0, offsetof(struct kvm_run, mmio.phys_addr) - offsetof(struct kvm_run, mmio), sizeof(MEMBER(struct kvm_run, mmio.phys_addr)), IS_SIGNED(MEMBER(struct kvm_run, mmio.phys_addr)));
  field("data", "u8", 8, offsetof(struct kvm_run, mmio.data) - offsetof(struct kvm_run, mmio), sizeof(MEMBER(struct kvm_run, mmio.data)), IS_SIGNED(MEMBER(struct kvm_run, mmio.data)[0]));
  field("len", "u32", 0, offsetof(struct kvm_run, mmio.len) - offsetof(struct kvm_run, mmio), sizeof(MEMBER(struct kvm_run, mmio.len)), IS_SIGNED(MEMBER(struct kvm_run, mmio.len)));
  field("is_write", "u8", 0, offsetof(struct kvm_run, mmio.is_write) - offsetof(struct kvm_run, mmio), sizeof(MEMBER(struct kvm_run, mmio.is_write)), IS_SIGNED(MEMBER(struct kvm_run, mmio.is_write)));
  end(sizeof(MEMBER(struct kvm_run, mmio)), _Alignof(__typeof__(MEMBER(struct kvm_run, mmio))));

  begin("/// The exit union. Only the two arms the first guest needs are named.", "Exit", 1);
  field("io", "ExitIo", 0, 0, sizeof(MEMBER(struct kvm_run, io)), -1);
  field("mmio", "ExitMmio", 0, 0, sizeof(MEMBER(struct kvm_run, mmio)), -1);
  field("padding", "u8", 256, 0, sizeof(MEMBER(struct kvm_run, padding)), -1);
  // The union is anonymous too. It runs from `io` to `kvm_valid_regs`.
  end(offsetof(struct kvm_run, kvm_valid_regs) - offsetof(struct kvm_run, io), 8);

  begin("", "Run", 0);
  F("request_interrupt_window", "u8", struct kvm_run, request_interrupt_window);
  F("immediate_exit", "u8", struct kvm_run, immediate_exit);
  A("padding1", "u8", 6, struct kvm_run, padding1);
  F("exit_reason", "u32", struct kvm_run, exit_reason);
  F("ready_for_interrupt_injection", "u8", struct kvm_run, ready_for_interrupt_injection);
  F("if_flag", "u8", struct kvm_run, if_flag);
  F("flags", "u16", struct kvm_run, flags);
  F("cr8", "u64", struct kvm_run, cr8);
  F("apic_base", "u64", struct kvm_run, apic_base);
  field("exit", "Exit", 0, offsetof(struct kvm_run, io), offsetof(struct kvm_run, kvm_valid_regs) - offsetof(struct kvm_run, io), -1);
  F("kvm_valid_regs", "u64", struct kvm_run, kvm_valid_regs);
  F("kvm_dirty_regs", "u64", struct kvm_run, kvm_dirty_regs);
  OPAQUE("sync", 2048, struct kvm_run, s);
  END(struct kvm_run);

  begin("/// `struct kvm_cpuid_entry2`: one CPUID leaf.", "CpuidEntry", 0);
  F("function", "u32", struct kvm_cpuid_entry2, function);
  F("index", "u32", struct kvm_cpuid_entry2, index);
  F("flags", "u32", struct kvm_cpuid_entry2, flags);
  F("eax", "u32", struct kvm_cpuid_entry2, eax);
  F("ebx", "u32", struct kvm_cpuid_entry2, ebx);
  F("ecx", "u32", struct kvm_cpuid_entry2, ecx);
  F("edx", "u32", struct kvm_cpuid_entry2, edx);
  A("padding", "u32", 3, struct kvm_cpuid_entry2, padding);
  END(struct kvm_cpuid_entry2);

  begin("/// `struct kvm_cpuid2` with room for `CPUID_ENTRIES` leaves. `nent` says\n/// how many are in use.", "Cpuid", 0);
  F("nent", "u32", struct kvm_cpuid2, nent);
  F("padding", "u32", struct kvm_cpuid2, padding);
  FLEX("entries", "CpuidEntry", CPUID_ENTRIES, struct kvm_cpuid2, entries);
  END_FLEX(CPUID_ENTRIES, struct kvm_cpuid2, entries);

  begin("/// `struct kvm_msr_entry`: one model-specific register.", "MsrEntry", 0);
  F("index", "u32", struct kvm_msr_entry, index);
  F("reserved", "u32", struct kvm_msr_entry, reserved);
  F("data", "u64", struct kvm_msr_entry, data);
  END(struct kvm_msr_entry);

  begin("/// `struct kvm_msrs` with room for `MSR_ENTRIES` registers. `nmsrs` says\n/// how many are in use.", "Msrs", 0);
  F("nmsrs", "u32", struct kvm_msrs, nmsrs);
  F("pad", "u32", struct kvm_msrs, pad);
  FLEX("entries", "MsrEntry", MSR_ENTRIES, struct kvm_msrs, entries);
  END_FLEX(MSR_ENTRIES, struct kvm_msrs, entries);

  begin("/// `struct kvm_fpu`. The register stacks are bytes: eight x87 registers\n/// of 16 bytes and sixteen SSE registers of 16 bytes.", "Fpu", 0);
  OPAQUE("fpr", 128, struct kvm_fpu, fpr);
  F("fcw", "u16", struct kvm_fpu, fcw);
  F("fsw", "u16", struct kvm_fpu, fsw);
  F("ftwx", "u8", struct kvm_fpu, ftwx);
  F("pad1", "u8", struct kvm_fpu, pad1);
  F("last_opcode", "u16", struct kvm_fpu, last_opcode);
  F("last_ip", "u64", struct kvm_fpu, last_ip);
  F("last_dp", "u64", struct kvm_fpu, last_dp);
  OPAQUE("xmm", 256, struct kvm_fpu, xmm);
  F("mxcsr", "u32", struct kvm_fpu, mxcsr);
  F("pad2", "u32", struct kvm_fpu, pad2);
  END(struct kvm_fpu);

  begin("/// `struct kvm_lapic_state`: the local APIC's register page, as bytes.", "LapicState", 0);
  OPAQUE("regs", 1024, struct kvm_lapic_state, regs);
  END(struct kvm_lapic_state);

  begin("/// `struct kvm_pit_config`.", "PitConfig", 0);
  F("flags", "u32", struct kvm_pit_config, flags);
  A("pad", "u32", 15, struct kvm_pit_config, pad);
  END(struct kvm_pit_config);

  begin("/// `struct kvm_irq_level`. `irq` is the member C shares with `status`.", "IrqLevel", 0);
  F("irq", "u32", struct kvm_irq_level, irq);
  F("level", "u32", struct kvm_irq_level, level);
  END(struct kvm_irq_level);

  fwrite(out, 1, out_len, stdout);
  return 0;
}
