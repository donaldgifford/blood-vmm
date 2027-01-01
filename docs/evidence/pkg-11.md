# PKG-11 • x86_64 long mode setup in `machine`

Recorded 2027-01-01. Fields are defined in [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md). This is a package record. It covers two Phase 3 tasks in [IMPL-0002](../impl/0002-delivery-roadmap.md): extend the x86_64 setup module for CPU mode and CPUID as functions that need no `Machine` layer, and keep the setup neutral about how the kernel is entered.

```yaml
id: PKG-11
status: PASS
revision: 2e2cbfd
host: Linux 6.18.68 x86_64
compiler_and_flags: blood 0.0.30 (b47e811c, store vintage 0a10e4f8), development and release profiles
header_manifest: null
commands: ["tests/run.sh"]
expected: "A vCPU can be started in 64-bit long mode as the Linux 64-bit boot protocol wants, with the tables, CPUID, boot registers, local APIC pins and FPU state that the P14 C reference sets, through a machine and on a vCPU made from kvm alone"
observed: "A 64-bit guest on KVM reported 64-bit operands, the boot parameter and stack registers it was given, fast strings, the hypervisor bit, and long mode enabled and active. The same setup was accepted on a vCPU made from kvm alone, and its local APIC read back the two pin modes. 210 tests passed in both profiles, 16 of them new, and 30 planted defects were each caught"
artifacts: ["pkg/machine/arch/x86_64/", "pkg/machine/lib.blood", "pkg/machine/machine_tests.blood"]
platform_symbols: []
capabilities: []
wrapper_adr: null
reproducer: null
blocked_dependents: []
decision: "The x86_64 setup is pure Blood and needs no Machine layer. The next step copies a kernel into guest memory and boots it"
reviewer: pending
```

## What was built

All of it is in the module `machine.x86_64`, under `pkg/machine/arch/x86_64/`.

| File | What it adds |
| --- | --- |
| `gdt.blood` | `gdt_entry` packs a segment descriptor. `segment_from_gdt` gives the `kvm_segment` for one |
| `long_mode.blood` | `Tables` says where the boot tables go. `tables` returns them as bytes. `long_mode_sregs` points a vCPU's registers at them |
| `cpu.blood` | `boot_cpuid`, `boot_msrs`, `lint` and `boot_fpu` are values. `set_msrs` and `set_lint` apply two of them to a vCPU |
| `setup.blood` | `Start` gains `Linux64`. `apply` sets the registers, the FPU and the segments for it |

`Machine.run` gives a vCPU that starts as `Linux64` the host's CPUID and the boot registers before `apply`. A real-mode start is unchanged.

## Nothing needs a machine

[RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md) and [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md) require that a consumer can do without `machine` whatever `machine` does.

- **Values and bytes.** `tables` touches no guest memory. It returns three ranges of bytes and the caller copies them, as `linux_loader` returns a plan. A caller with its own memory type can use it.
- **Functions on a `kvm.Vcpu`.** `apply`, `set_msrs` and `set_lint` need `kvm.Host` and nothing else.
- **Tested that way.** Two tests make a VM and a vCPU from `kvm` alone, with no `Machine` layer, and run the whole setup on it: one on the fake host and one on KVM.

The functions still live in the package `machine`, so a consumer that wants them depends on it and on what it depends on. Moving them to a package of their own is cheap if a consumer needs that.

## How the kernel is entered is a variant

`Start.Linux64` is the Linux 64-bit boot protocol: the entry point in `rip`, the boot parameters in `rsi`, a stack, interrupts off. PVH enters a kernel in 32-bit protected mode with a different descriptor table and a different register. It would be a second variant and a second private function, beside this one. The tables, CPUID, boot registers and pins do not depend on which is used.

Firecracker's `regs.rs` has the same split: one function with a branch for each boot protocol.

## Checked against upstream

Read from Firecracker's `src/vmm/src/arch/x86_64/` on its main branch on 2027-01-01: `gdt.rs`, `regs.rs`, `msr.rs` and `interrupts.rs`.

| What | Result |
| --- | --- |
| `gdt_entry` and the fields of `kvm_segment_from_gdt`, with the limit scaled when counted in pages | Same |
| The three descriptors, and their packed values in Firecracker's own test | Same |
| Page tables: one entry, one entry, then 512 pages of 2 MiB | Same |
| `cr0`, `cr3`, `cr4` and `efer` for long mode | Same |
| Registers: `rflags` of 2, `rip`, `rsp` and `rbp` at the stack, `rsi` at the boot parameters | Same |
| FPU: control word 0x37F, MXCSR 0x1F80 | Same |
| Local pins: LINT0 as ExtINT, LINT1 as NMI | Same |
| Boot registers | Firecracker sets the same ten, then `MSR_MTRRdefType`. That one is not set here |

The values themselves come from the C reference of [P14](p14.md), which boots the pinned kernel with them. It does not set `MSR_MTRRdefType` either.

The CPUID changes are P14's: the hypervisor bit, the APIC id and a cache line size in leaf 1, the energy bias hint removed from leaf 6, and the APIC id in leaf 0xB. Firecracker's CPUID handling is much larger and was not compared.

## What the guest showed

A 68-byte program in 64-bit code writes six bytes to port 0xE9 and halts. It ran in a machine on KVM in both profiles.

| Byte | What it shows |
| --- | --- |
| 0x42 | A 64-bit constant shifted right by 32: operands are 64 bits wide |
| 0x70 | `rsi` holds the boot parameter address, 0x7000 |
| 0xF0 | `rsp` holds the stack address, 0x8FF0 |
| 0x01 | `MSR_IA32_MISC_ENABLE` reads as fast strings |
| 0x80 | CPUID leaf 1 has the hypervisor bit |
| 0x05 | `EFER` has long mode enabled and active |

That the program ran at all shows the page tables map its address and the code segment is a 64-bit one.

## Planted defects

Thirty, each caught. Twenty-eight are caught without KVM, by the tests of values and the fake host's trace. Two can only be seen by the guest: the boot parameters in the wrong register, and a stack pointer left at zero.

## Not covered

- **No kernel was booted.** Nothing copies a kernel, a command line or boot parameters into guest memory yet. That is the next task.
- **The FPU state does not reach the guest.** On this host `KVM_SET_FPU` before the guest first uses the FPU is not applied: [PKG-09](pkg-09.md). The guest gets the same two values by default, so a boot is not affected. No test here shows the guest's FPU state.
- **The machine creates no interrupt controller.** `set_lint` is tested on a vCPU made from `kvm`, with `Vm.create_irq_chip` called first. `Machine.run` does not call it. Delivering an interrupt is its own task.
- **One vCPU.** `boot_cpuid` takes an APIC id and was run with 0.
- **Memory above the first GiB is not mapped** by the boot tables. A start whose entry point is above it is refused with `EINVAL`. The kernel builds its own tables early in its boot.
- **A register the host refuses is `EINVAL` from `Machine.run`.** `set_msrs` names the register. The machine's error type has no place for the name.
- **`MSR_MTRRdefType` is not set,** as above.
- **PVH is not built.**
