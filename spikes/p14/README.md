# P14: boot the pinned Linux kernel from a C reference

Phase 3 boots Linux through the Blood packages. This spike boots it from one
C file first, so that the kernel, the memory map and the list of KVM calls
are known to work before any package is written against them. It plays the
part for Phase 3 that the P07 C reference played for the first guest.

No Blood is involved.

| File | What it is |
| --- | --- |
| `reference.c` | A VMM in one file: loads the kernel and initramfs, sets up one vCPU in long mode, and serves a serial port and the keyboard controller's reset |
| `init.c` | All of guest userspace: prints one marker on the console and asks for a restart. No C library |
| `mkcpio.sh` | Writes an initramfs holding that init, the same bytes every time |
| `tools/guest-kernel/kernel.lock` | The kernel pin: name, size, SHA-256 and URL |

## What the runner checks

```sh
spikes/p14/run.sh
```

1. **Ten boots.** Each must print the marker once on COM1 and end with the
   guest asking the keyboard controller for a reset. The console must show
   `/init` running and no panic.
2. **Controls.** An initramfs whose init is empty must not pass. A kernel
   image cut short must be refused before the guest runs.
3. **Planted defects.** Built without the pointer to the boot parameters, or
   without a memory map, the guest must not reach the marker.

The runner needs `/dev/kvm`. The first run downloads the kernel, about 28 MB,
to a cache outside the repository.

## The frozen memory map

| Address | Holds |
| --- | --- |
| `0x500` | GDT: null, 64-bit code, data, TSS |
| `0x520` | IDT: one empty entry |
| `0x7000` | Boot parameters, the "zero page" |
| `0x8ff0` | Boot stack pointer |
| `0x9000`, `0xa000`, `0xb000` | Page tables: the first gibibyte mapped to itself in 2 MiB pages |
| `0x20000` | Kernel command line |
| `0x9fc00` | End of low RAM in the memory map |
| `0x100000` | Start of high RAM |
| `0x1000000` | The kernel, at the physical addresses in its ELF program headers |
| Top of RAM, page aligned | The initramfs |
| `0xfffbc000`, `0xfffbd000` | KVM's identity map page and TSS pages, outside RAM |

RAM is 256 MiB at address zero. The low addresses are the ones rust-vmm's
vmm-reference uses.

## What it does not cover

See [the evidence record](../../docs/evidence/p14.md).
