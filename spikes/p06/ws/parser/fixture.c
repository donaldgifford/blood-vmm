// P06 oracle: exit records laid out by the real kernel header. The Blood
// parser reads these bytes, so its offsets are checked against the header
// and not against a second hand-written copy.

#include <linux/kvm.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

enum { P06_DATA = 4096 };

// Fills `out` with one exit record. Returns sizeof(struct kvm_run), or 0
// when `len` is too small or `kind` is unknown.
uint64_t p06_fill(uint32_t kind, uint8_t *out, size_t len) {
  struct kvm_run run;
  if (len < P06_DATA + 16 || len < sizeof(run)) {
    return 0;
  }
  memset(out, 0, len);
  memset(&run, 0, sizeof(run));
  switch (kind) {
  case 0:
    run.exit_reason = KVM_EXIT_IO;
    run.io.direction = KVM_EXIT_IO_OUT;
    run.io.size = 1;
    run.io.port = 0xE9;
    run.io.count = 1;
    run.io.data_offset = P06_DATA;
    out[P06_DATA] = 0x42;
    break;
  case 1:
    run.exit_reason = KVM_EXIT_IO;
    run.io.direction = KVM_EXIT_IO_IN;
    run.io.size = 2;
    run.io.port = 0x1F0;
    run.io.count = 3;
    run.io.data_offset = P06_DATA;
    break;
  case 2:
    run.exit_reason = KVM_EXIT_MMIO;
    run.mmio.phys_addr = 0xFEE000B0ULL;
    run.mmio.len = 4;
    run.mmio.is_write = 1;
    memcpy(run.mmio.data, "\x11\x22\x33\x44\x55\x66\x77\x88", 8);
    break;
  case 3:
    run.exit_reason = KVM_EXIT_MMIO;
    run.mmio.phys_addr = 0xD0000000ULL;
    run.mmio.len = 8;
    run.mmio.is_write = 0;
    break;
  case 4:
    run.exit_reason = KVM_EXIT_HLT;
    break;
  case 5:
    run.exit_reason = KVM_EXIT_SHUTDOWN;
    break;
  case 6:
    run.exit_reason = KVM_EXIT_FAIL_ENTRY;
    run.fail_entry.hardware_entry_failure_reason = 0x8000000000000021ULL;
    run.fail_entry.cpu = 3;
    break;
  case 7:
    run.exit_reason = KVM_EXIT_INTR;
    break;
  default:
    return 0;
  }
  memcpy(out, &run, sizeof(run));
  return sizeof(run);
}

// Where the reply to an MMIO read goes, by the header's own field offset.
uint64_t p06_mmio_data_offset(void) { return offsetof(struct kvm_run, mmio.data); }
