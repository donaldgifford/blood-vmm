// The whole of guest userspace: print one marker on the console and ask
// for a restart. No C library.
#define SYS_write 1
#define SYS_open 2
#define SYS_mount 165
#define SYS_reboot 169
#define SYS_mkdir 83
#define SYS_exit 60

static long syscall4(long n, long a, long b, long c, long d) {
  long ret;
  register long r10 __asm__("r10") = d;
  __asm__ volatile("syscall" : "=a"(ret) : "a"(n), "D"(a), "S"(b), "d"(c), "r"(r10) : "rcx", "r11", "memory");
  return ret;
}

static const char marker[] = "blood-vmm: userspace is up, marker 7f3a9c51\n";

void _start(void) {
  syscall4(SYS_mkdir, (long)"/dev", 0755, 0, 0);
  syscall4(SYS_mount, (long)"devtmpfs", (long)"/dev", (long)"devtmpfs", 0);
  long fd = syscall4(SYS_open, (long)"/dev/console", 1, 0, 0);
  if (fd < 0) fd = 1;
  syscall4(SYS_write, fd, (long)marker, sizeof marker - 1, 0);
  // LINUX_REBOOT_CMD_RESTART. With reboot=k the kernel uses the keyboard controller.
  syscall4(SYS_reboot, 0xfee1dead, 672274793, 0x01234567, 0);
  for (;;) syscall4(SYS_exit, 1, 0, 0, 0);
}
