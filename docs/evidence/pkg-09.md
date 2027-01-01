# PKG-09 • The KVM requests a Linux boot needs

Recorded 2026-12-31. Fields are defined in [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md). This is a package record. It covers the Phase 3 task in [IMPL-0002](../impl/0002-delivery-roadmap.md) that adds to `kvm_bindings` and `kvm` the nine requests [P14](p14.md) made and the packages lacked.

```yaml
id: PKG-09
status: PASS
revision: 30f47fb
host: Linux 6.18.68 x86_64, Intel VT-x with unrestricted guest, 16 CPUs, /dev/kvm read-write
compiler_and_flags: blood 0.0.29 (60aab0c7, store vintage 0a10e4f8), development and release profiles. gcc 16.2.0 for the generator and the oracle
header_manifest: pkg/kvm_bindings/x86_64/manifest.txt
commands: ["tools/kvm-bindgen/run.sh --check", "tests/run.sh"]
expected: "kvm can create the in-kernel interrupt controllers and timer, drive an interrupt line, and give a vCPU its CPUID, MSRs, local APIC state and FPU state, and a guest sees what it was given"
observed: "A real-mode guest on KVM reported the CPUID bit, the register value and the FPU control word it was given, and its interrupt controller showed the lines that were raised. The local APIC read back the mode it was given. With no controllers, the timer, the line and the local APIC were refused. Fifteen planted defects were each caught"
artifacts: ["tools/kvm-bindgen/gen.c", "pkg/kvm_bindings/x86_64/", "pkg/kvm/", "tests/conformance/kvm_abi/"]
platform_symbols: ["ioctl"]
capabilities: ["C02", "C03"]
wrapper_adr: null
reproducer: null
blocked_dependents: []
decision: "The nine requests are pure Blood. machine can now do the x86_64 boot setup P14 does in C"
reviewer: pending
```

## What was added

| Request | `kvm` call | On |
| --- | --- | --- |
| `KVM_SET_IDENTITY_MAP_ADDR` | `Vm.set_identity_map_addr` | VM |
| `KVM_CREATE_IRQCHIP` | `Vm.create_irq_chip` | VM |
| `KVM_CREATE_PIT2` | `Vm.create_pit2` | VM |
| `KVM_IRQ_LINE` | `Vm.set_irq_line`, `Vm.pulse_irq_line` | VM |
| `KVM_GET_SUPPORTED_CPUID` | `Kvm.supported_cpuid` | Device |
| `KVM_SET_CPUID2` | `Vcpu.set_cpuid2` | vCPU |
| `KVM_SET_MSRS` | `Vcpu.set_msrs` | vCPU |
| `KVM_GET_LAPIC`, `KVM_SET_LAPIC` | `Vcpu.lapic`, `Vcpu.set_lapic` | vCPU |
| `KVM_SET_FPU` | `Vcpu.set_fpu` | vCPU |

`KVM_SET_IDENTITY_MAP_ADDR` was already a constant in `kvm_bindings` with no call in `kvm`. The other nine request numbers, three capability IDs and eight structures are new lines in the generator's allowlist. `abi.blood` now holds 23 requests and 17 structures.

## Two structures C ends with a flexible array

`struct kvm_cpuid2` and `struct kvm_msrs` end in an array with no length. Blood has no such field. The generator declares each with a fixed number of entries: 256 CPUID leaves and 16 registers. It checks the header, the place the entries start and the size of one entry against C.

- **A count says how many entries are in use.** `kvm` refuses a count above the room before the host is called, and refuses a kernel answer that claims more leaves than fit.
- **256 leaves** is more than this host reports and more than the 80 that vmm-reference allows for. A host that reports more is refused by the kernel with `E2BIG`. That path was not exercised on a real host.
- **A `Cpuid` is 10,248 bytes and is copied when passed.** The lint advises against copyable structures this large. It is passed a handful of times when a vCPU is set up and never while a guest runs, so it stays as it is.

## What a guest was shown to see

The test guest is 46 bytes of real-mode code. It writes one byte to a port for each thing it was given.

| Given | How the guest reads it | Seen |
| --- | --- | --- |
| CPUID with the hypervisor bit of leaf 1 on | `cpuid` | Bit on |
| The same with the bit off | `cpuid` | Bit off |
| `0x5A` in the SYSENTER_CS register | `rdmsr` | `0x5A` |
| FPU control word `0x027F` | `fnstcw` | High byte `0x02` |
| Nothing raised | The interrupt controller's pending requests | Lines 3 and 4 clear |
| A pulse on line 4 | The same | Line 4 pending |
| Line 3 held high | The same | Lines 3 and 4 pending |

The guest keeps interrupts off, so a raised line stays pending and can be read. Nothing here delivers an interrupt to a handler.

Not seen through the guest: the local APIC's LINT1 mode, which is read back with `KVM_GET_LAPIC`, and the timer, which is shown to exist because a second one is refused with `EEXIST`.

## A control word set before first use does not reach the guest

On this host, `KVM_SET_FPU` on a vCPU whose guest has not yet touched the FPU did not change what the guest read. The guest read the default control word, `0x037F`, and the request reported success. After the guest had executed one FPU instruction, the same request took effect. The test guest loads a value onto the FPU stack first for that reason.

- **How it was seen.** The first version of the test set the word before the first run and failed. Changing its assertion to the default, `0x03`, made it pass. That version is not in the repository.
- **Why, from the kernel source.** Read on 2027-01-01 in Linux v6.18, which is not the exact build this host runs. `kvm_arch_vcpu_ioctl_set_fpu` in `arch/x86/kvm/x86.c` copies the fields into the legacy area of the guest's saved state and does nothing else. A new guest's saved state is made by `fpstate_init_user` in `arch/x86/kernel/fpu/core.c`, which marks no part of it as in use. On a host that restores with XSAVE, a part not marked in use is restored to its default, whatever the legacy area holds. That matches what was seen. It was not confirmed by tracing the kernel.
- **The request never sets MXCSR.** The same function copies no `mxcsr`, and the word does not appear anywhere in that file. The `mxcsr` field of `Fpu` is ignored by this kernel in both directions. The test sets the default, `0x1F80`, so it could not have shown this.
- **What follows for saving and restoring a vCPU:** use `KVM_GET_XSAVE` and `KVM_SET_XSAVE`, as Firecracker and Cloud Hypervisor do. `Vcpu.set_fpu` is enough for a boot and for nothing more.
- **It does not affect the boot.** P14 and vmm-reference set `0x037F` and `0x1F80`, which are the defaults.

## Checks that do not need KVM

- **The fake host** records each request, and the tests check the order of a whole boot setup. A failure injected at each of twelve points leaves no descriptor, mapping or slot behind.
- **A pulse lowers the line even when raising it failed.**
- **`set_msrs` returns how many registers the kernel set.** A count below the number asked for is the index of the register that was refused, on the fake host and, with a register no host has, on KVM. As first built it failed with `EINVAL` on a short count. It was changed on 2027-01-01 to return the count, as kvm-ioctls does, so that a caller can name the register: [issue 24](https://github.com/donaldgifford/blood-vmm/issues/24).
- **The C oracle** in `tests/conformance/kvm_abi` now compares the fourteen new constants and the sizes and alignments of the eight new structures, and passes each structure between C and Blood. For the two tables it writes and reads the last entry.

## Planted defects

Fifteen, each caught: controllers or timer never created, a line never raised or raised one place off, a pulse that leaves the line high or skips lowering it, the kernel not told how many leaves fit, three unchecked counts, the count of registers set lost, and CPUID, registers, FPU and local APIC never sent. The gate now plants 134 defects in all.

## Not covered

- **The identity map address.** The call succeeds. Nothing shows the kernel using the page, and a host with unrestricted guest does not need it.
- **An interrupt delivered to a guest handler,** and the timer firing. The first Linux boot through the packages will exercise both.
- **Reading back CPUID, MSRs or FPU state from the host.** The matching `GET` requests are not in the allowlist. The guest is the check.
- **`machine`.** No x86_64 boot setup uses these calls yet, and `vm_superio.Trigger` is not yet tied to `Vm.pulse_irq_line`. Those are the next Phase 3 tasks.
- **More than one vCPU, AMD hosts, other kernels.**
