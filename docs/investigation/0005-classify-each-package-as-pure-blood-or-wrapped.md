---
id: INV-0005
title: "Classify each package as pure Blood or wrapped"
status: In Progress
author: Donald Gifford
created: 2026-12-24
---

<!-- markdownlint-disable-file MD025 MD041 -->

# INV-0005: Classify each package as pure Blood or wrapped

<!--toc:start-->
<!-- markdownlint-capture -->
<!-- markdownlint-disable MD013 -->
- [Question](#question)
- [Hypothesis](#hypothesis)
- [Context](#context)
- [Approach](#approach)
- [Environment](#environment)
- [Findings](#findings)
  - [Capabilities](#capabilities)
  - [Packages](#packages)
  - [Reading the tables](#reading-the-tables)
- [Conclusion](#conclusion)
- [Recommendation](#recommendation)
- [References](#references)
<!-- markdownlint-restore -->
<!--toc:end-->

<!--docz:question:start-->
## Question

For each package in [RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md), can it be written in pure Blood with direct platform FFI on the pinned compiler, or does it need a Rust or C wrapper?

<!--docz:question:end-->

<!--docz:hypothesis:start-->
## Hypothesis

Most packages are range, register and protocol logic and will be pure Blood. The uncertainty sits in a few capabilities at the host boundary: ioctl call shapes, C layouts with unions, raw access to mapped memory, atomics on that memory, signal delivery and native thread identity. A wrapper, where one is needed, will be needed for one capability and not for a whole package.

<!--docz:hypothesis:end-->

<!--docz:context:start-->
## Context

**Triggered by:** [RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md) · [INV-0004](0004-adversarially-review-the-initial-documentation-set.md)

RFC-0001 does not decide where wrappers go. It asks for each one to be recorded in an ADR when the need is found and tracked against the upstream Blood standard library. This document is the tracker. It stays open while Phase 0 runs.

How to use it:

- When an experiment in [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md) records a result, update the capability it answers.
- When a capability becomes Wrapper, write the ADR and link it in the row.
- A package's status follows from its capabilities. Once every one is answered, the package can get its design and implementation plan.
- Recheck every Wrapper and Blocked row on each compiler upgrade by rerunning the spikes.
- The same rule applies to design choices as to code: take the pure Blood approach first and name the fallback. DESIGN-0001's memory ownership is the first example.

<!--docz:context:end-->

<!--docz:approach:start-->
## Approach

1. List the Blood capabilities the packages need from the language, standard library and FFI.
2. Tie each capability to the experiment that answers it.
3. List each package with the capabilities it depends on.
4. Record status as results arrive.

| Status | Meaning |
| --- | --- |
| Unknown | No test result yet |
| Pure | Works in Blood with direct platform FFI. Evidence linked |
| Wrapper | Needs a Rust or C wrapper. ADR linked |
| Blocked | No pure path and no accepted wrapper yet |

<!--docz:approach:end-->

<!--docz:environment:start-->
## Environment

| Component | Version / Value |
| --- | --- |
| Blood | 0.0.30 (b47e811c, store vintage 0a10e4f8). First run on 0.0.21 (ecd70744) |
| Host | Linux 6.18.68 x86_64 |
| Tracker state as of | 2027-01-01, P00 to P08, P04b and P11 to P14 rerun on 0.0.30 with no change in result |

Statuses apply to this compiler. A new compiler means a new pass over the table.

<!--docz:environment:end-->

<!--docz:findings:start-->
## Findings

### Capabilities

| ID | Capability | Answered by | Evidence so far | Status | ADR |
| --- | --- | --- | --- | --- | --- |
| C01 | Multi-package workspace with enforced dependencies | P00 | [P00](../evidence/p00.md) passed. Two clean builds agree in both profiles. The compiler refuses an undeclared use of a workspace member since 0.0.26. `tools/depcheck` enforces which dependencies the design allows | Pure | |
| C02 | FFI call shapes for `ioctl`: no argument, scalar, const pointer, writable pointer, with errno | P01 | [P01](../evidence/p01.md) passed all four shapes and errno in both profiles. [P05](../evidence/p05.md) used them on `/dev/kvm` and matched C | Pure | |
| C03 | C-compatible layouts: nested structures, unions, explicit padding | P02 | [P02](../evidence/p02.md) passed. Six KVM structures match the kernel headers in size, alignment and field position, with 26 constants. Unions are `@repr(C, union)` structs, and a structure member is reached under `std.Unsafe` | Pure | |
| C04 | Owned OS mappings with stable addresses and raw access to mapped bytes | P03 | [P03](../evidence/p03.md) passed. A linear owner over `mmap` keeps its address through moves, and 1,000 cycles leave nothing mapped | Pure | |
| C05 | Owned resources the compiler will not copy or release twice | P04, P11 | [P04](../evidence/p04.md) passed on a fake host. Ten misuse cases from a second package fail to compile. Eleven since 0.0.22, which also refuses reading a private field from outside. [P04b](../evidence/p04b.md) showed borrowing ties RAM to a slot across packages, with nineteen more refused cases. [P11](../evidence/p11.md) repeated it on real KVM with owners in four packages: 1,000 lifecycles in one process with no growth, and a release in order after every injected failure | Pure | |
| C06 | Bounded parsing of kernel-written memory that survives optimization | P06, P07 | [P06](../evidence/p06.md) decodes exit records through a bounded page service, with six controls that fail when a check is removed. [P07](../evidence/p07.md) ran that parser over a real run page: two exits read from the same addresses decoded differently in the release profile, 100 runs out of 100. Input and MMIO exits are covered by fixtures only | Pure | |
| C07 | A native thread with stable identity that can block in a syscall | P08 | [P08](../evidence/p08.md): a forked worker kept one thread ID from start to close while blocked in `KVM_RUN`, in 2,004 trials, and the controller kept running. The worker borrows a pool thread. A dedicated or pinned thread is untested | Pure | |
| C08 | Signal delivery to a chosen thread, with a handler or a signal mask | P08 | [P08](../evidence/p08.md): `tgkill` to the worker with the signal unblocked only inside `KVM_RUN` stopped a busy guest 1,002 times out of 1,002 in each profile. No handler runs. The handler path is untried | Pure | |
| C09 | Atomic load and store with ordering on externally mapped memory | P09 | `std.rt.atomic_load_at` is rejected in an external package on 0.0.21 (INV-0002). Other public APIs are untested | Unknown | |
| C10 | epoll, eventfd and timerfd | P10 | Declarations exist in `std/os/poll.blood` | Unknown | |

Five capabilities are settled and none needed a wrapper. Both caveats recorded on 0.0.21 are gone on 0.0.26: the compiler now refuses an undeclared dependency, and another package can no longer read a private field. The host service still takes a key that only its package can build, because a public service's operations are callable from outside. C09 still carries the only evidence that points toward a gap, and it has not been retried since 0.0.21.

### Packages

| Package | rust-vmm | Depends on | Decided by | Status | ADR |
| --- | --- | --- | --- | --- | --- |
| `vmm_sys` | vmm-sys-util | C02, C04, C05 | P01, P03, P04 | Pure | Built in `pkg/vmm_sys`. [PKG-01](../evidence/pkg-01.md) |
| `kvm_bindings` | kvm-bindings | C03 | P02 | Pure | Built in `pkg/kvm_bindings`. Hand-written at first, [PKG-01](../evidence/pkg-01.md), and generated from the kernel headers since [PKG-08](../evidence/pkg-08.md) |
| `kvm` | kvm-ioctls | C02, C03, C05, C06 | P05, P06, P07 | Pure | Built in `pkg/kvm`. [PKG-02](../evidence/pkg-02.md), corrected by [PKG-03](../evidence/pkg-03.md) so that a vCPU borrows its VM. The requests a Linux boot needs were added in [PKG-09](../evidence/pkg-09.md) |
| `vm_memory` | vm-memory | C04, C05. C09 for concurrent access | P03, P04, P09 | Unknown | Built in `pkg/vm_memory` with synchronous access only, which needs C04 and C05. [PKG-02](../evidence/pkg-02.md). The status waits on C09 |
| `vm_device` | vm-device | None | Its own tests | Pure | Built in `pkg/vm_device`: a bus and a device service. [PKG-03](../evidence/pkg-03.md) |
| `machine` | none | C05, C07, C08 | P08, P11 | Pure | Built in `pkg/machine` for one vCPU that can be paused, resumed and stopped. [PKG-03](../evidence/pkg-03.md), [PKG-04](../evidence/pkg-04.md). It starts a vCPU in real mode or in 64-bit long mode: [PKG-11](../evidence/pkg-11.md) |
| `vm_allocator` | vm-allocator | None | Its own tests | Pure | Built in `pkg/vm_allocator`: an address pool and an ID pool. [PKG-05](../evidence/pkg-05.md) |
| `vm_superio` | vm-superio | None | Its own tests | Pure | Built in `pkg/vm_superio`: a serial port and a reset controller. [PKG-07](../evidence/pkg-07.md) |
| `linux_loader` | linux-loader | None | Its own tests | Pure | Built in `pkg/linux_loader`: an ELF load plan, a command line and the boot parameters page. It uses no other package. [PKG-10](../evidence/pkg-10.md) |
| `event_manager` | event-manager | C05, C10 | P10 | Unknown | |
| `virtio_bindings` | virtio-bindings | C03 | P02 method, applied later | Pure | |
| `virtio_queue` | virtio-queue | C09 | P09 | Unknown | |
| `virtio_device` | vm-virtio | C09, C10 | P09, P10 | Unknown | |
| `blood_vmm` | none | Inherits from the packages it composes | Phase 5 | Unknown | |

All packages depend on C01. It is left out of the column to keep the rows readable.

### Reading the tables

- `vm_device`, `vm_allocator`, `vm_superio` and `linux_loader` need nothing from the host boundary. They are the likeliest pure Blood packages and need no Phase 0 result to start.
- A package is marked Pure once every capability it lists is Pure. That is a statement about Blood, made before the package exists. Its own tests still have to pass.
- `vmm_sys`, `kvm_bindings`, `virtio_bindings` and `kvm` have everything they need. `vm_memory` waits on C09 only for concurrent access.
- P07 runs a real-mode guest from pure Blood: it writes a byte to a port and halts, and the trace matches a C reference.
- KVM requests that take no argument must still pass a zero. A two-argument `ioctl` binding fails or passes by chance. P07 found this and P05 was corrected.
- C09 does not block the first guest. It blocks concurrent device access, so `virtio_queue` and `virtio_device` wait on it.
- A busy guest can be stopped from another thread with a signal mask and no handler. P08 measured about 23 microseconds from signal to return.

<!--docz:findings:end-->

<!--docz:conclusion:start-->
## Conclusion

**Answer:** Inconclusive so far. Eight of fourteen packages are classified, all Pure.

Eight of ten capabilities are Pure and none has needed a wrapper. This document concludes when each package in scope is Pure, Wrapper or Blocked with evidence, which is the success condition RFC-0001 sets.

<!--docz:conclusion:end-->

<!--docz:recommendation:start-->
## Recommendation

1. Phase 2's packages are built: `vm_allocator`, with [PKG-05](../evidence/pkg-05.md) as its record, and `vm_superio`, with [PKG-07](../evidence/pkg-07.md). The worker lifecycle is in `machine` for one vCPU, as [ADR-0003](../adr/0003-serve-each-vcpu-from-one-call-that-a-control-value-steers.md) decides, with [PKG-04](../evidence/pkg-04.md) as its record. More than one vCPU needs its own experiment first: a worker thread cannot borrow the VM. [PKG-06](../evidence/pkg-06.md) records an audit of the built packages against the rust-vmm sources and what it changed. Generating `kvm_bindings` is what it left, and [PKG-08](../evidence/pkg-08.md) did it.
2. Run P09 and P10 when device work is near. They answer C09 and C10, which only the virtio and event packages need.
3. Keep every owner that the kernel ties to another tied in the types. PKG-03 found a vCPU that could outlive its VM, with a C program that shows the guest reading freed RAM. Check each new owner against what the kernel keeps alive, not only against which descriptor was closed.
4. Deliver the serial port's interrupt to a guest. `vm_superio`'s serial port is the first real device on the `vm_device` bus, and it counts its interrupts: `machine` has no interrupt controller yet.
5. Treat C09 as the first likely wrapper ADR. If P09 finds no public API with the required ordering, the choice is a wrapper or an upstream change.
6. Group the design and implementation work by status once rows settle. Pure packages can share one plan. A package with a wrapper gets its ADR first.

<!--docz:recommendation:end-->

<!--docz:references:start-->
## References

[RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md) · [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md) · [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md) · [IMPL-0002](../impl/0002-delivery-roadmap.md) · [INV-0001](0001-prepare-blood-vmm-for-phase-0.md) · [INV-0002](0002-evaluate-blood-and-rust-vmm-precedents.md) · [INV-0004](0004-adversarially-review-the-initial-documentation-set.md) · [ADRs](../adr/README.md)

<!--docz:references:end-->
