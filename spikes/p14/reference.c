// A C reference that boots an uncompressed x86_64 Linux kernel on KVM with
// the 64-bit boot protocol, as rust-vmm's vmm-reference does, and prints a
// transcript the Blood packages must reproduce.
//
// Usage: reference VMLINUX INITRAMFS [seconds]
//
// The guest's console goes to stdout. One line about the run goes to
// stderr: result=reset when the guest asked the keyboard controller for a
// reset, which is how the init in init.c ends.
//
// Built with -DPLANT_NO_ZERO_PAGE or -DPLANT_NO_E820, the boot is broken on
// purpose, so run.sh can show that its checks fail when the boot does.
#define _GNU_SOURCE
#include <asm/bootparam.h>
#include <elf.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/kvm.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

// The frozen memory map.
#define RAM_SIZE (256ull << 20)
#define GDT_ADDR 0x500ull
#define IDT_ADDR 0x520ull
#define ZERO_PAGE 0x7000ull
#define BOOT_STACK 0x8ff0ull
#define PML4_ADDR 0x9000ull
#define PDPTE_ADDR 0xa000ull
#define PDE_ADDR 0xb000ull
#define CMDLINE_ADDR 0x20000ull
#define CMDLINE_MAX 4096ull
#define EBDA_START 0x9fc00ull
#define HIGH_RAM_START 0x100000ull
#define TSS_ADDR 0xfffbd000ull
#define IDENTITY_MAP_ADDR 0xfffbc000ull
#define COM1 0x3f8
#define COM1_IRQ 4
#define I8042_COMMAND 0x64

static const char cmdline[] = "console=ttyS0 reboot=k panic=1 pci=off";

static uint8_t *ram;
static int vm_fd;

static void die(const char *what) {
  fprintf(stderr, "reference: %s: %s\n", what, strerror(errno));
  exit(1);
}

static uint8_t *slurp(const char *file, size_t *len) {
  int fd = open(file, O_RDONLY | O_CLOEXEC);
  struct stat st;
  if (fd < 0 || fstat(fd, &st) != 0) die(file);
  uint8_t *buf = malloc((size_t)st.st_size);
  if (buf == NULL || read(fd, buf, (size_t)st.st_size) != st.st_size) die(file);
  close(fd);
  *len = (size_t)st.st_size;
  return buf;
}

// Copies each PT_LOAD segment to its physical address. Returns the entry.
static uint64_t load_elf(const uint8_t *image, size_t len, uint64_t *end) {
  const Elf64_Ehdr *eh = (const Elf64_Ehdr *)image;
  if (len < sizeof *eh || memcmp(eh->e_ident, ELFMAG, SELFMAG) != 0 || eh->e_ident[EI_CLASS] != ELFCLASS64 ||
      eh->e_ident[EI_DATA] != ELFDATA2LSB || eh->e_machine != EM_X86_64 || eh->e_phentsize != sizeof(Elf64_Phdr)) {
    errno = ENOEXEC;
    die("kernel image");
  }
  *end = 0;
  for (unsigned i = 0; i < eh->e_phnum; i++) {
    const Elf64_Phdr *ph = (const Elf64_Phdr *)(image + eh->e_phoff + i * sizeof *ph);
    if (ph->p_type != PT_LOAD || ph->p_filesz == 0) continue;
    if (ph->p_offset + ph->p_filesz > len || ph->p_paddr < HIGH_RAM_START || ph->p_paddr + ph->p_memsz > RAM_SIZE) {
      errno = ERANGE;
      die("kernel segment");
    }
    memcpy(ram + ph->p_paddr, image + ph->p_offset, ph->p_filesz);
    if (ph->p_paddr + ph->p_memsz > *end) *end = ph->p_paddr + ph->p_memsz;
  }
  return eh->e_entry;
}

__attribute__((unused)) static void add_e820(struct boot_params *bp, uint64_t addr, uint64_t size) {
  bp->e820_table[bp->e820_entries].addr = addr;
  bp->e820_table[bp->e820_entries].size = size;
  bp->e820_table[bp->e820_entries].type = 1;  // RAM
  bp->e820_entries++;
}

static void write_boot_params(uint64_t initrd_addr, uint64_t initrd_len) {
  struct boot_params *bp = (struct boot_params *)(ram + ZERO_PAGE);
  memset(bp, 0, sizeof *bp);
  bp->hdr.type_of_loader = 0xff;
  bp->hdr.boot_flag = 0xaa55;
  bp->hdr.header = 0x53726448;  // "HdrS"
  bp->hdr.kernel_alignment = 0x1000000;
  bp->hdr.cmd_line_ptr = CMDLINE_ADDR;
  bp->hdr.cmdline_size = sizeof cmdline;
  bp->hdr.ramdisk_image = (uint32_t)initrd_addr;
  bp->hdr.ramdisk_size = (uint32_t)initrd_len;
#ifndef PLANT_NO_E820
  add_e820(bp, 0, EBDA_START);
  add_e820(bp, HIGH_RAM_START, RAM_SIZE - HIGH_RAM_START);
#endif
  memcpy(ram + CMDLINE_ADDR, cmdline, sizeof cmdline);
}

static void segment(struct kvm_segment *s, uint16_t selector, uint16_t flags) {
  memset(s, 0, sizeof *s);
  s->base = 0;
  s->limit = 0xffffffff;
  s->selector = selector;
  s->type = flags & 0xf;
  s->s = (flags >> 4) & 1;
  s->dpl = (flags >> 5) & 3;
  s->present = (flags >> 7) & 1;
  s->avl = (flags >> 12) & 1;
  s->l = (flags >> 13) & 1;
  s->db = (flags >> 14) & 1;
  s->g = (flags >> 15) & 1;
}

static uint64_t gdt_entry(uint16_t flags, uint32_t base, uint32_t limit) {
  return ((uint64_t)(base & 0xff000000) << 32) | ((uint64_t)(flags & 0xf0ff) << 40) | ((uint64_t)(limit & 0xf0000) << 32) |
         ((uint64_t)(base & 0x00ffffff) << 16) | (limit & 0xffff);
}

static void setup_vcpu(int kvm, int vcpu, uint64_t entry) {
  // CPUID: what KVM supports, marked as running under a hypervisor.
  struct {
    struct kvm_cpuid2 head;
    struct kvm_cpuid_entry2 entries[256];
  } cpuid;
  memset(&cpuid, 0, sizeof cpuid);
  cpuid.head.nent = 256;
  if (ioctl(kvm, KVM_GET_SUPPORTED_CPUID, &cpuid) != 0) die("KVM_GET_SUPPORTED_CPUID");
  for (unsigned i = 0; i < cpuid.head.nent; i++) {
    struct kvm_cpuid_entry2 *e = &cpuid.entries[i];
    if (e->function == 1) {
      e->ecx |= 1u << 31;
      e->ebx = 8u << 8;
    }
    if (e->function == 6) e->ecx &= ~(1u << 3);
    if (e->function == 0xb) e->edx = 0;
  }
  if (ioctl(vcpu, KVM_SET_CPUID2, &cpuid) != 0) die("KVM_SET_CPUID2");

  // The boot MSRs of vmm-reference: all zero but fast strings.
  static const uint32_t zeroed[] = {0x174, 0x175, 0x176, 0xc0000081, 0xc0000083, 0xc0000102, 0xc0000084, 0xc0000082, 0x10};
  struct {
    struct kvm_msrs head;
    struct kvm_msr_entry entries[10];
  } msrs;
  memset(&msrs, 0, sizeof msrs);
  for (unsigned i = 0; i < 9; i++) msrs.entries[i].index = zeroed[i];
  msrs.entries[9].index = 0x1a0;  // IA32_MISC_ENABLE
  msrs.entries[9].data = 1;       // fast strings
  msrs.head.nmsrs = 10;
  if (ioctl(vcpu, KVM_SET_MSRS, &msrs) != 10) die("KVM_SET_MSRS");

  // Long mode with the first gibibyte mapped to itself in 2 MiB pages.
  uint64_t gdt[4] = {0, gdt_entry(0xa09b, 0, 0xfffff), gdt_entry(0xc093, 0, 0xfffff), gdt_entry(0x808b, 0, 0xfffff)};
  memcpy(ram + GDT_ADDR, gdt, sizeof gdt);
  memset(ram + IDT_ADDR, 0, 8);
  uint64_t *pml4 = (uint64_t *)(ram + PML4_ADDR), *pdpte = (uint64_t *)(ram + PDPTE_ADDR), *pde = (uint64_t *)(ram + PDE_ADDR);
  memset(pml4, 0, 0x3000);
  pml4[0] = PDPTE_ADDR | 3;
  pdpte[0] = PDE_ADDR | 3;
  for (uint64_t i = 0; i < 512; i++) pde[i] = (i << 21) | 0x83;

  struct kvm_sregs sregs;
  if (ioctl(vcpu, KVM_GET_SREGS, &sregs) != 0) die("KVM_GET_SREGS");
  segment(&sregs.cs, 0x08, 0xa09b);
  segment(&sregs.ds, 0x10, 0xc093);
  sregs.es = sregs.fs = sregs.gs = sregs.ss = sregs.ds;
  segment(&sregs.tr, 0x18, 0x808b);
  sregs.gdt.base = GDT_ADDR;
  sregs.gdt.limit = sizeof gdt - 1;
  sregs.idt.base = IDT_ADDR;
  sregs.idt.limit = 7;
  sregs.cr0 |= 0x80000001;  // PG | PE
  sregs.cr3 = PML4_ADDR;
  sregs.cr4 |= 0x20;        // PAE
  sregs.efer |= 0x500;      // LME | LMA
  if (ioctl(vcpu, KVM_SET_SREGS, &sregs) != 0) die("KVM_SET_SREGS");

  // LINT0 as ExtINT and LINT1 as NMI, so the PIC reaches the CPU.
  struct kvm_lapic_state lapic;
  if (ioctl(vcpu, KVM_GET_LAPIC, &lapic) != 0) die("KVM_GET_LAPIC");
  uint32_t *lvt0 = (uint32_t *)(lapic.regs + 0x350), *lvt1 = (uint32_t *)(lapic.regs + 0x360);
  *lvt0 = (*lvt0 & ~0x700u) | 0x700;
  *lvt1 = (*lvt1 & ~0x700u) | 0x400;
  if (ioctl(vcpu, KVM_SET_LAPIC, &lapic) != 0) die("KVM_SET_LAPIC");

  struct kvm_fpu fpu;
  memset(&fpu, 0, sizeof fpu);
  fpu.fcw = 0x37f;
  fpu.mxcsr = 0x1f80;
  if (ioctl(vcpu, KVM_SET_FPU, &fpu) != 0) die("KVM_SET_FPU");

  struct kvm_regs regs;
  memset(&regs, 0, sizeof regs);
  regs.rflags = 2;
  regs.rip = entry;
  regs.rsp = regs.rbp = BOOT_STACK;
#ifndef PLANT_NO_ZERO_PAGE
  regs.rsi = ZERO_PAGE;
#endif
  if (ioctl(vcpu, KVM_SET_REGS, &regs) != 0) die("KVM_SET_REGS");
}

// ─── A 16550A, enough for the kernel's driver ───────────────────────

static struct {
  uint8_t ier, iir, lcr, mcr, scr, dll, dlh;
} uart = {.iir = 1, .lcr = 3, .mcr = 8, .dll = 12};
static unsigned long uart_bytes, uart_irqs;

static void uart_irq(void) {
  struct kvm_irq_level line = {.irq = COM1_IRQ, .level = 1};
  ioctl(vm_fd, KVM_IRQ_LINE, &line);
  line.level = 0;
  ioctl(vm_fd, KVM_IRQ_LINE, &line);
  uart_irqs++;
}

static void uart_thre(void) {
  if ((uart.ier & 2) != 0 && (uart.iir & 2) == 0) {
    uart.iir = (uart.iir & ~1) | 2;
    uart_irq();
  }
}

static void uart_write(unsigned reg, uint8_t value) {
  int dlab = (uart.lcr & 0x80) != 0;
  if (reg == 0 && dlab) uart.dll = value;
  else if (reg == 1 && dlab) uart.dlh = value;
  else if (reg == 0) {
    if (write(STDOUT_FILENO, &value, 1) == 1) uart_bytes++;
    uart_thre();
  } else if (reg == 1) {
    uart.ier = value & 0xf;
    uart_thre();
  } else if (reg == 3) uart.lcr = value;
  else if (reg == 4) uart.mcr = value;
  else if (reg == 7) uart.scr = value;
}

static uint8_t uart_read(unsigned reg) {
  int dlab = (uart.lcr & 0x80) != 0;
  if (reg == 0) return dlab ? uart.dll : 0;
  if (reg == 1) return dlab ? uart.dlh : uart.ier;
  if (reg == 2) {
    uint8_t v = uart.iir | 0xc0;
    uart.iir = 1;
    return v;
  }
  if (reg == 3) return uart.lcr;
  if (reg == 4) return uart.mcr;
  if (reg == 5) return 0x60;
  if (reg == 6) return 0xb0;
  if (reg == 7) return uart.scr;
  return 0;
}

static void timed_out(int sig) {
  (void)sig;
  static const char msg[] = "\nresult=timeout\n";
  if (write(STDERR_FILENO, msg, sizeof msg - 1) < 0) _exit(3);
  _exit(2);
}

int main(int argc, char **argv) {
  if (argc < 3) {
    fprintf(stderr, "usage: reference VMLINUX INITRAMFS [seconds]\n");
    return 64;
  }
  signal(SIGALRM, timed_out);
  alarm(argc > 3 ? (unsigned)atoi(argv[3]) : 20);

  int kvm = open("/dev/kvm", O_RDWR | O_CLOEXEC);
  if (kvm < 0) die("/dev/kvm");
  vm_fd = ioctl(kvm, KVM_CREATE_VM, 0);
  if (vm_fd < 0) die("KVM_CREATE_VM");
  if (ioctl(vm_fd, KVM_SET_TSS_ADDR, TSS_ADDR) != 0) die("KVM_SET_TSS_ADDR");
  uint64_t identity = IDENTITY_MAP_ADDR;
  if (ioctl(vm_fd, KVM_SET_IDENTITY_MAP_ADDR, &identity) != 0) die("KVM_SET_IDENTITY_MAP_ADDR");
  if (ioctl(vm_fd, KVM_CREATE_IRQCHIP, 0) != 0) die("KVM_CREATE_IRQCHIP");
  struct kvm_pit_config pit = {.flags = KVM_PIT_SPEAKER_DUMMY};
  if (ioctl(vm_fd, KVM_CREATE_PIT2, &pit) != 0) die("KVM_CREATE_PIT2");

  ram = mmap(NULL, RAM_SIZE, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
  if (ram == MAP_FAILED) die("mmap");
  struct kvm_userspace_memory_region region = {.slot = 0, .guest_phys_addr = 0, .memory_size = RAM_SIZE, .userspace_addr = (uint64_t)ram};
  if (ioctl(vm_fd, KVM_SET_USER_MEMORY_REGION, &region) != 0) die("KVM_SET_USER_MEMORY_REGION");

  size_t kernel_len, initrd_len;
  uint8_t *kernel = slurp(argv[1], &kernel_len), *initrd = slurp(argv[2], &initrd_len);
  uint64_t kernel_end, entry = load_elf(kernel, kernel_len, &kernel_end);
  // The initramfs goes at the top of RAM, on a page boundary.
  uint64_t initrd_addr = (RAM_SIZE - initrd_len) & ~0xfffull;
  if (initrd_addr < kernel_end) {
    errno = ENOMEM;
    die("initramfs");
  }
  memcpy(ram + initrd_addr, initrd, initrd_len);
  write_boot_params(initrd_addr, initrd_len);

  int vcpu = ioctl(vm_fd, KVM_CREATE_VCPU, 0);
  if (vcpu < 0) die("KVM_CREATE_VCPU");
  long run_len = ioctl(kvm, KVM_GET_VCPU_MMAP_SIZE, 0);
  struct kvm_run *run = mmap(NULL, (size_t)run_len, PROT_READ | PROT_WRITE, MAP_SHARED, vcpu, 0);
  if (run == MAP_FAILED) die("mmap run");
  setup_vcpu(kvm, vcpu, entry);

  fprintf(stderr, "entry=0x%lx kernel_end=0x%lx initrd=0x%lx+%zu\n", entry, kernel_end, initrd_addr, initrd_len);
  unsigned long exits = 0;
  for (;;) {
    if (ioctl(vcpu, KVM_RUN, 0) != 0) {
      if (errno == EINTR) continue;
      die("KVM_RUN");
    }
    exits++;
    if (run->exit_reason == KVM_EXIT_IO) {
      uint8_t *data = (uint8_t *)run + run->io.data_offset;
      for (uint32_t i = 0; i < run->io.count; i++, data += run->io.size) {
        uint16_t port = run->io.port;
        if (run->io.direction == KVM_EXIT_IO_OUT) {
          if (port >= COM1 && port < COM1 + 8 && run->io.size == 1) uart_write(port - COM1, data[0]);
          if (port == I8042_COMMAND && data[0] == 0xfe) {
            fprintf(stderr, "\nresult=reset exits=%lu serial_bytes=%lu serial_irqs=%lu\n", exits, uart_bytes, uart_irqs);
            return 0;
          }
        } else {
          memset(data, 0xff, run->io.size);
          if (port >= COM1 && port < COM1 + 8 && run->io.size == 1) data[0] = uart_read(port - COM1);
          if (port == 0x64 || port == 0x60) memset(data, 0, run->io.size);
        }
      }
    } else if (run->exit_reason == KVM_EXIT_MMIO) {
      if (!run->mmio.is_write) memset(run->mmio.data, 0xff, sizeof run->mmio.data);
    } else if (run->exit_reason == KVM_EXIT_HLT || run->exit_reason == KVM_EXIT_SHUTDOWN) {
      fprintf(stderr, "\nresult=%s exits=%lu\n", run->exit_reason == KVM_EXIT_HLT ? "halt" : "shutdown", exits);
      return 1;
    } else {
      fprintf(stderr, "\nresult=exit_%u exits=%lu\n", run->exit_reason, exits);
      return 1;
    }
  }
}
