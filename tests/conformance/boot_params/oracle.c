// Boot parameters oracle. Compiled against the real Linux UAPI header, so
// every field below is where the kernel reads it. Never linked into a
// package.

#include <asm/bootparam.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

uint64_t bp_sizeof(void) { return sizeof(struct boot_params); }

uint64_t bp_e820_max(void) { return E820_MAX_ENTRIES_ZEROPAGE; }

// A page for a direct boot, built field by field as a C VMM would.
void bp_fill(struct boot_params *p, uint32_t alignment, uint32_t cmdline, uint32_t cmdline_size,
             uint32_t ramdisk, uint32_t ramdisk_size) {
  memset(p, 0, sizeof(*p));
  p->hdr.type_of_loader = 0xff;
  p->hdr.boot_flag = 0xaa55;
  p->hdr.header = 0x53726448;
  p->hdr.kernel_alignment = alignment;
  p->hdr.cmd_line_ptr = cmdline;
  p->hdr.cmdline_size = cmdline_size;
  p->hdr.ramdisk_image = ramdisk;
  p->hdr.ramdisk_size = ramdisk_size;
}

void bp_add_e820(struct boot_params *p, uint64_t addr, uint64_t size, uint32_t type) {
  struct boot_e820_entry *e = &p->e820_table[p->e820_entries];
  e->addr = addr;
  e->size = size;
  e->type = type;
  p->e820_entries++;
}
