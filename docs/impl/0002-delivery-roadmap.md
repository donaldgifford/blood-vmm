---
id: IMPL-0002
title: "Delivery roadmap"
status: Draft
author: Donald Gifford
created: 2026-12-24
---

<!-- markdownlint-disable-file MD024 MD025 MD041 -->

# IMPL-0002: Delivery roadmap

<!--toc:start-->
<!-- markdownlint-capture -->
<!-- markdownlint-disable MD013 -->
- [Objective](#objective)
- [Scope](#scope)
  - [In Scope](#in-scope)
  - [Out of Scope](#out-of-scope)
- [Implementation Phases](#implementation-phases)
  - [Phase 0: Validate](#phase-0-validate)
    - [Tasks](#tasks)
    - [Success Criteria](#success-criteria)
  - [Phase 1: Core packages](#phase-1-core-packages)
    - [Tasks](#tasks-1)
    - [Success Criteria](#success-criteria-1)
  - [Phase 2: Managed execution](#phase-2-managed-execution)
    - [Tasks](#tasks-2)
    - [Success Criteria](#success-criteria-2)
  - [Phase 3: Boot Linux](#phase-3-boot-linux)
    - [Tasks](#tasks-3)
    - [Success Criteria](#success-criteria-3)
  - [Phase 4: Devices](#phase-4-devices)
    - [Tasks](#tasks-4)
    - [Success Criteria](#success-criteria-4)
  - [Phase 5: blood-vmm library](#phase-5-blood-vmm-library)
    - [Tasks](#tasks-5)
    - [Success Criteria](#success-criteria-5)
  - [Phase 6: Cloud Hypervisor's machine shape](#phase-6-cloud-hypervisors-machine-shape)
    - [Tasks](#tasks-6)
    - [Success Criteria](#success-criteria-6)
  - [Phase 7: Expansion](#phase-7-expansion)
    - [Tasks](#tasks-7)
    - [Success Criteria](#success-criteria-7)
- [File Changes](#file-changes)
- [Testing Plan](#testing-plan)
- [Dependencies](#dependencies)
  - [Order within Phase 0](#order-within-phase-0)
  - [Parallel tracks](#parallel-tracks)
  - [Without hardware](#without-hardware)
- [References](#references)
<!-- markdownlint-restore -->
<!--toc:end-->

<!--docz:objective:start-->
## Objective

**Implements:** [RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md) · [DESIGN-0001](../design/0001-kvm-ownership-and-execution.md) · [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md)

Order the work from the first experiment to the `blood-vmm` library. Deliver independently testable Blood packages first, then compose them. The guest examples are the integration tests.

<!--docz:objective:end-->

<!--docz:scope:start-->
## Scope

<!--docz:in-scope:start-->
### In Scope

- The order and merge checks for the Phase 0 experiments in [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md).
- Phases 1–7, from the core packages to the composed library and later extensions.
- Parallel tracks for more than one contributor.
- The integration contracts for booting Linux and for VirtIO.

<!--docz:in-scope:end-->

<!--docz:out-of-scope:start-->
### Out of Scope

- Applications, including a future `blood-firecracker`.
- Calendar commitments. No estimate here assumes a contributor count or host availability.
- Production deployment.

<!--docz:out-of-scope:end-->
<!--docz:scope:end-->

## Implementation Phases

Phases are numbered 0–7. Phase 0 is the feasibility work that IMPL-0001 specifies. A package enters a later phase once [INV-0005](../investigation/0005-classify-each-package-as-pure-blood-or-wrapped.md) classifies it. A package may get its own design and implementation plan at that point, or several pure Blood packages may share one. Check a task only when evidence is available.

---

<!--docz:phase:start-->
### Phase 0: Validate

The tasks are review units. The numbers identify units and do not force a merge queue. A single owner coordinates changes to the generated ABI manifest. Other branches consume a checked-in fixture version until the next agreed update.

<!--docz:tasks:start-->
#### Tasks

- [ ] **01 • Foundation.** Start immediately. Minimal multi-package build, CI profiles and evidence format. P00 passes.
- [ ] **02 • C reference.** Start immediately. Reproducible header report and guest reference source. Validate the payload independently.
- [ ] **03 • Host boundary.** After 01. P01 comparison, `vmm_sys` and explicit platform symbol grants.
- [ ] **04 • ABI subset.** Alongside 03, after 02. Final P02 round trip after 03. Commit a small reviewed `kvm_bindings` subset.
- [ ] **05 • Ownership.** After 01. Design the fake ledger early. Integrate P03 and P04 into `vm_memory` and the slot owner after 03.
- [ ] **06 • Exit protocol.** After 01. Synthetic P06 corpus, then layout-specific tests after 04.
- [ ] **07 • KVM smoke.** After 03 and the request subset of 04. Test `kvm` with P05, separating host and implementation errors.
- [ ] **08 • First guest.** After 04–07. P07 reference parity and P11 normal cycles.
- [ ] **09 • Cancellation.** Prototype after 01. Real P08 integration after 08, then P11 mixed lifecycle.
- [ ] **10 • Memory ordering.** After P03. P09 reviewed contract and evidence.
- [ ] **11 • Reactor.** After 05. P10 independent wakeup and cleanup tests.

<!--docz:tasks:end-->

<!--docz:criteria:start-->
#### Success Criteria

- Every gate in IMPL-0001 has a recorded status with evidence.
- Every capability in INV-0005 that Phase 0 can answer has a status.
- Each wrapper found has an ADR.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->
### Phase 1: Core packages

Start `vmm_sys` and `kvm_bindings` during Phase 0. Build `kvm` and `vm_memory` in parallel, then `machine`.

<!--docz:tasks:start-->
#### Tasks

- [x] Test `vmm_sys` and `kvm_bindings` independently. [PKG-01](../evidence/pkg-01.md)
- [x] Test `kvm` and `vm_memory` independently. [PKG-02](../evidence/pkg-02.md)
- [x] Add `vm_device` for the bus and device interface. [PKG-03](../evidence/pkg-03.md)
- [x] Add the `machine` owner with its x86_64 setup module. [PKG-03](../evidence/pkg-03.md)
- [x] Build the guest example through public packages only. Any wrapper in the link is covered by an accepted ADR. `examples/hello_guest` links no wrapper. [PKG-03](../evidence/pkg-03.md)

<!--docz:tasks:end-->

<!--docz:criteria:start-->
#### Success Criteria

- Each package passes its own tests in both build modes.
- The public API guest example passes P07 and normal P11, matching the Phase 0 spike results.
- The spikes remain in place as upgrade reproducers.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->
### Phase 2: Managed execution

Starts after the managed worker gate. The serial model and address allocator are independent of the worker and of each other.

<!--docz:tasks:start-->
#### Tasks

- [x] Decide how a vCPU lasts across pause and resume. [P12](../evidence/p12.md) tried the shapes, and [ADR-0003](../adr/0003-serve-each-vcpu-from-one-call-that-a-control-value-steers.md) chose one.
- [x] Add the worker lifecycle to `machine`, as ADR-0003 decides. [PKG-04](../evidence/pkg-04.md) is the record. It covers one vCPU.
- [x] Build `vm_superio` with its own example. [PKG-07](../evidence/pkg-07.md), `examples/serial_guest`.
- [x] Build `vm_allocator` with its own example. [PKG-05](../evidence/pkg-05.md), `examples/board_plan`. [P13](../evidence/p13.md) compared three structures for it.

<!--docz:tasks:end-->

<!--docz:criteria:start-->
#### Success Criteria

- A busy guest is stopped and joined. Met, and it can be paused and resumed: [PKG-04](../evidence/pkg-04.md).
- Serial output is routed. Met: a guest on real KVM echoes text through the port in [PKG-07](../evidence/pkg-07.md).
- Overlapping resources are rejected. Met: [PKG-05](../evidence/pkg-05.md).

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->
### Phase 3: Boot Linux

Build the loader and x86 machine setup in parallel against a frozen memory map.

Start with a fixed x86 boot protocol and one known kernel build. Agree on RAM ranges for boot parameters, command line, kernel, stack, page tables if needed and initramfs. The loader validates image bounds before writing. Machine setup owns CPU mode, supported CPUID policy, interrupts and timers. The serial model handles the register behavior the chosen console needs. Disk, network and a full device manager are not prerequisites.

<!--docz:tasks:start-->
#### Tasks

- [x] Pin the kernel image, initramfs, command line and checksums. Decided on 2026-12-31: boot the uncompressed kernel that Firecracker publishes for its CI first, pinned by checksum, because it is known to work with a serial port and an i8042 reset. Then boot this host's NixOS kernel. No kernel is built from source. Pinned in `tools/guest-kernel/kernel.lock`, and booted from a C reference in [P14](../evidence/p14.md).
- [x] Generate `kvm_bindings` before it grows. [PKG-08](../evidence/pkg-08.md).
- [x] Freeze the memory map. It is the table in `spikes/p14/README.md`, and P14 boots with it.
- [x] Build `linux_loader` with its own example. [PKG-10](../evidence/pkg-10.md).
- [x] Add to `kvm_bindings` and `kvm` the nine requests P14 needed that they lack: the interrupt controller and timer, CPUID, MSRs, the local APIC, the FPU and an interrupt line. [PKG-09](../evidence/pkg-09.md).
- [x] Before the long mode work, make the package gate faster ([issue 27](https://github.com/donaldgifford/blood-vmm/issues/27)) and move to Blood 0.0.30 ([issue 26](https://github.com/donaldgifford/blood-vmm/issues/26)), in that order. The gate went from 1,311 to about 350 seconds.
- [ ] Copy the pieces of a `linux_loader` plan, the command line, the boot parameters and an initial RAM disk into guest memory from the boot example. A helper for it may live in a package. Nothing is forced through `machine`.
- [x] Extend the x86_64 setup module in `machine` for CPU mode, CPUID, interrupts and timers, as functions that take a `kvm.Vcpu` and do not need the `Machine` layer. [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md) has the rule. [PKG-11](../evidence/pkg-11.md). The controllers and the timer are `kvm` calls already, and the machine does not create them yet: that belongs to delivering an interrupt, below.
- [ ] Boot the pinned kernel from an example that does not use `machine`, and run it in the gate. It proves the rule.
- [ ] Deliver a device's interrupt to the guest. `vm_superio`'s serial port raises its line through `Trigger` and nothing injects it yet: [PKG-07](../evidence/pkg-07.md).
- [ ] End the session when the guest asks for a reset. The `I8042` in `vm_superio` raises a reset line that nothing acts on yet.
- [ ] Feed the serial port from another thread while the guest runs. PKG-07 fed it before the run only.
- [x] Write a tiny init that prints a unique marker and powers off. `spikes/p14/init.c` prints it and asks for a restart, which the keyboard controller turns into a reset.
- [ ] After the first Blood boot, spike more than one vCPU. [ADR-0003](../adr/0003-serve-each-vcpu-from-one-call-that-a-control-value-steers.md) leaves it undecided because a worker thread cannot borrow the VM. Moved forward from the last phase by [issue 24](https://github.com/donaldgifford/blood-vmm/issues/24).
- [ ] After the first Blood boot, spike RAM that grows and RAM backed by a memfd or a file. [ADR-0001](../adr/0001-tie-guest-ram-to-kvm-slots-with-borrowed-pins-inside-a-machine.md) proved slot changes inside reserved RAM only, and `vm_memory` makes anonymous mappings only.
- [ ] Write the matrix of what Firecracker and Cloud Hypervisor need from each package, with each gap marked built, planned or a recorded limit. Build it from the two monitors' source and record it as an investigation. Both are full targets: [RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md).
- [x] Keep the x86_64 setup neutral about how the kernel is entered. The Linux 64-bit boot protocol comes first. PVH, which Cloud Hypervisor uses, must be able to sit beside it. The protocol is a variant of `Start`: [PKG-11](../evidence/pkg-11.md).
- [ ] After the first Blood boot, build the PVH start structure in `linux_loader` and boot the pinned kernel through it. The loader finds the entry point and nothing enters a kernel through it yet.
- [ ] Read a bzImage in `linux_loader`, for this host's kernel.

<!--docz:tasks:end-->

<!--docz:criteria:start-->
#### Success Criteria

- The pinned kernel and initramfs print the userspace marker over COM1 and request shutdown.
- A timeout reports the last boot stage reached.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->
### Phase 4: Devices

The reactor follows P10. The queue follows P09 and the memory package. The VirtIO-MMIO transport and block device follow both.

Begin with a split queue, one producer role and one consumer role, a fixed maximum size and no optional features. Start with a synchronous backend. Add notifications and interrupt injection only after queue correctness. Keep network access disabled for the disk demonstration.

<!--docz:tasks:start-->
#### Tasks

- [ ] Build `event_manager`.
- [ ] Add `KVM_IRQFD` and `KVM_IOEVENTFD` to `kvm`, after P10. Both consumers deliver device interrupts through eventfds.
- [ ] Add `add_virtio_mmio_device` to the `linux_loader` command line.
- [ ] Build `virtio_bindings` and `virtio_queue`. Test descriptor bounds, chain limits, loops, alignment, index wrap, read/write direction, reset and notification ordering against synthetic memory.
- [ ] Build the VirtIO-MMIO transport in `virtio_device`.
- [ ] Add a read-only block device.

<!--docz:tasks:end-->

<!--docz:criteria:start-->
#### Success Criteria

- A known block is read from a disposable read-only image.
- Malformed descriptor chains are rejected.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->
### Phase 5: blood-vmm library

Compose the machine, loader and selected devices behind one public API, as a reference composition of one machine shape. No package requires it.

<!--docz:tasks:start-->
#### Tasks

- [ ] Compose `blood_vmm` from the validated packages.
- [ ] Exercise its lifecycle API from a separate Blood example.

<!--docz:tasks:end-->

<!--docz:criteria:start-->
#### Success Criteria

- A downstream example uses only the public API for a repeatable cold start, a bounded stop and error reporting.
- No resources remain after it exits.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->
### Phase 6: Cloud Hypervisor's machine shape

Add what a monitor of Cloud Hypervisor's shape needs and Firecracker's does not. RFC-0001 makes both full targets. The list below is from knowledge of the project. The matrix from Phase 3 confirms or corrects it before any of it is designed.

Each item starts with a design that adds its package to the map in DESIGN-0002, and a spike where Blood's ownership rules are in question.

<!--docz:tasks:start-->
#### Tasks

- [ ] Act on the two spikes from Phase 3: more than one vCPU, and hotplug of vCPUs and of RAM that was not reserved. Amend ADR-0001 and ADR-0003 with what they show.
- [ ] Add interrupt routing and MSI to `kvm`.
- [ ] Design and build PCI: configuration space, a bus, and VirtIO over PCI.
- [ ] Design and build ACPI tables.
- [ ] Design and build vhost-user, on RAM backed by a memfd.
- [ ] Boot the pinned kernel in this shape from an example: PVH, PCI and ACPI, with more than one vCPU.

<!--docz:tasks:end-->

<!--docz:criteria:start-->
#### Success Criteria

- The example boots to the userspace marker using packages only.
- It shares no code with the Firecracker-shaped example outside `pkg/`.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->
### Phase 7: Expansion

<!--docz:tasks:start-->
#### Tasks

- [ ] Evaluate ARM64, snapshots, vhost and process confinement, each on its own. ARM64 includes the PL031 clock, the one vm-superio device that `vm_superio` leaves out, an FDT and a PE image loader, and it splits the `kvm` host service, which carries x86_64 types today. The SMP experiment moved to Phase 3.
- [ ] For snapshots, add the XSAVE requests and the `GET` requests for CPUID, MSRs and FPU to `kvm`, and raise the MSR table above 16 entries. `KVM_SET_FPU` is good for a boot only: [PKG-09](../evidence/pkg-09.md).
- [ ] Decide a package for seccomp, which both consumers use and the package map lacks.
- [ ] Cut what a new `kvm` request costs. Each touches the host service, a raw declaration, the live layer and the fake layer.

<!--docz:tasks:end-->

<!--docz:criteria:start-->
#### Success Criteria

- Each accepted extension has a capability matrix and native tests.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:file-changes:start-->
## File Changes

| File | Action | Description |
| --- | --- | --- |
| `pkg/` | Create | The low-level packages, each with tests |
| `examples/` | Create | One example with each first public API |
| `pkg/blood_vmm/` | Create | The composed library |
| `docs/adr/` | Create | One ADR per wrapper and per accepted decision |

The package map is in [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md).

<!--docz:file-changes:end-->

<!--docz:testing:start-->
## Testing Plan

Each phase's success criteria are demonstrations. Record them in the evidence format IMPL-0001 defines. Four decision reviews sit between phases:

- [ ] After P07, review whether ABI coverage is sufficient to automate generation.
- [ ] After P11, review the actual unsafe surface, the wrapper count, stop latency distribution, failure traces and maintenance cost.
- [ ] Before enabling devices, require the memory review and transport ordering tests.
- [ ] Before any untrusted workload, schedule a separate isolation assessment.

<!--docz:testing:end-->

<!--docz:dependencies:start-->
## Dependencies

### Order within Phase 0

For one developer, use P00 → P01 → P02 → P05 → P03 → P04 → P06 → P07 → normal P11 → P08 → full P11 → P09 → P10. Get an early hardware result before spending time on a full binding generator. The first guest needs neither the reactor nor the queue memory model.

For several contributors, use this graph.

```mermaid
flowchart TD
    T["P00 Toolchain"] --> F["P01 Host calls"]
    T --> B["P02 C layouts"]
    T --> X["P06 Synthetic exits"]
    T --> W["P08 Worker prototype"]
    F --> A["P02 ABI comparison"]
    B --> A
    A --> K["P05 Live VM"]
    A --> E["P06 Verified parser"]
    X --> E
    F --> M["P03 Mapping"]
    M --> O["P04 Ownership"]
    M --> S["P09 Shared memory"]
    O --> R["P10 Reactor"]
    K --> G["P07 First guest"]
    O --> G
    E --> G
    G --> N["P11 Normal cycles"]
    G --> C["P08 Busy stop"]
    W --> C
    C --> L["P11 Full lifecycle"]
    N --> L
```

### Parallel tracks

| Track | First work | Follow-on | Handoff |
| --- | --- | --- | --- |
| A • ABI and KVM | C oracle, host call comparison, request subset | VM and register operations | Versioned ABI report and valid VM handle |
| B • Memory and lifetime | Fake resource ledger, mappings and leases | Shared-memory review and allocator | Stable RAM and safe teardown |
| C • Execution | Exit fixtures and thread experiments | Guest loop and busy-stop tests | Exit protocol and joined workers |
| D • Conformance | Toolchain, C reference and hardware runner | Failure matrix, reactor and stress | Independent transcripts and regression evidence |

With two people, combine A with D and B with C. Agree first on a host error record, mapping length units, normalized exit format, owner graph and fixture revision. Use a single VM process per hardware test until parallel job isolation is proven.

### Without hardware

Progress on P00–P04, P06, preliminary P08, P09, P10 and simulated P11. Live acceptance stays pending.

<!--docz:dependencies:end-->

<!--docz:references:start-->
## References

[DESIGN-0001](../design/0001-kvm-ownership-and-execution.md) · [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md) · [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md) · [INV-0005](../investigation/0005-classify-each-package-as-pure-blood-or-wrapped.md)

<!--docz:references:end-->
