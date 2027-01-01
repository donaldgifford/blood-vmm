---
id: RFC-0001
title: "Build reusable KVM components in Blood"
status: Proposed
author: Donald Gifford
created: 2026-12-24
---

<!-- markdownlint-disable-file MD025 MD041 -->

# RFC-0001: Build reusable KVM components in Blood

<!--toc:start-->
<!-- markdownlint-capture -->
<!-- markdownlint-disable MD013 -->
- [Summary](#summary)
- [Problem Statement](#problem-statement)
  - [Who benefits](#who-benefits)
- [Proposed Solution](#proposed-solution)
  - [The consumers, and what a drop-in means](#the-consumers-and-what-a-drop-in-means)
- [Alternatives Considered](#alternatives-considered)
- [Risks and Mitigations](#risks-and-mitigations)
- [Success Criteria](#success-criteria)
  - [Review questions](#review-questions)
- [Amendments](#amendments)
- [References](#references)
<!-- markdownlint-restore -->
<!--toc:end-->

<!--docz:summary:start-->
## Summary

blood-vmm is a Blood implementation of [rust-vmm](https://github.com/rust-vmm): the low-level packages a virtual machine monitor is built from. The packages are meant to serve the monitors rust-vmm serves, with Firecracker and Cloud Hypervisor as the two to measure against. A `blood-vmm` library composes the packages as a reference. We start on Linux x86_64 with host operations, KVM bindings, typed KVM calls and guest memory.

Everything lives in this repository for now. Packages may move to their own repositories once they are stable.

Part of the work is exploration. We do not yet know which packages can be pure Blood with direct FFI and which will need a Rust or C wrapper. This RFC does not decide that. Each wrapper is recorded in an ADR when the need is found, and tracked against the upstream Blood standard library until it can be removed.

<!--docz:summary:end-->

<!--docz:problem:start-->
## Problem Statement

We want to control how a small VM starts, runs and stops, with the option to use it for short-lived agent workloads. rust-vmm provides those building blocks for Rust. Nothing equivalent exists for Blood.

What we cannot yet answer is how much of that stack Blood can express today. Blood is early pre-alpha. Its FFI, memory model and concurrency primitives have not been exercised against kernel interfaces such as KVM. Some operations will work through direct FFI. Others may need a wrapper until the language or its standard library catches up.

The expensive mistake would be to build a loader, device model and management service before discovering that an optimized build mishandles kernel-written memory or that a busy vCPU cannot be stopped reliably. Phase 0 puts those questions first.

### Who benefits

- A systems developer can create a VM without maintaining local copies of kernel constants.
- A VMM author can build a monitor of Firecracker's shape or of Cloud Hypervisor's from the packages, and choose its own devices, interrupt model and memory layout.
- A device author can work against checked guest addresses and simulated exits on a workstation without KVM.
- A future runtime integrator can launch a small guest and observe a deterministic shutdown contract. Scheduling, credentials and orchestration remain outside this library.
- Blood itself gains a concrete list of what a systems workload needs from its standard library.

<!--docz:problem:end-->

<!--docz:proposal:start-->
## Proposed Solution

Use one repository with a package for each rust-vmm component we need. Names are provisional. [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md) owns the layout.

| rust-vmm | Blood package | Role |
| --- | --- | --- |
| vmm-sys-util | `vmm_sys` | Descriptors, mappings, errno and host calls |
| kvm-bindings | `kvm_bindings` | Generated KVM types, requests and capability IDs |
| kvm-ioctls | `kvm` | System, VM and vCPU operations, exits |
| vm-memory | `vm_memory` | Guest ranges, regions and access rules |
| vm-device | `vm_device` | Bus and device interface |
| vm-allocator | `vm_allocator` | MMIO and IRQ reservations |
| linux-loader | `linux_loader` | Kernel image and boot parameters |
| vm-superio | `vm_superio` | Serial port |
| event-manager | `event_manager` | Reactor and notifications |
| vm-virtio | `virtio_bindings`, `virtio_queue`, `virtio_device` | VirtIO constants, queues and transport |

### The consumers, and what a drop-in means

rust-vmm has no composed library. Each monitor assembles the crates itself, because monitors differ at that level. Firecracker uses MMIO and legacy devices and no ACPI. Cloud Hypervisor uses PCI, ACPI and hotplug. The packages here have to serve both shapes.

A package is a drop-in for its rust-vmm crate when a monitor of either shape can be written against it and is not forced off it by a missing capability. It does not mean the same names or signatures as the Rust crate. Blood's ownership rules give some packages a different surface. It does not mean this project ports either monitor.

Three rules follow:

- **No package requires the composition.** Whatever `machine` and the `blood-vmm` library do, a consumer can do from `kvm` and the other packages directly. At least one example proves it by booting a guest without them.
- **The `blood-vmm` library is a reference composition.** It shows one machine shape. A consumer may use it, copy from it or ignore it.
- **A decision that fits only one machine shape is recorded as a limit.** It gets an experiment before more is built on it. One vCPU and RAM fixed for the life of a machine are the two known today.

Applications stay out of scope. A downstream monitor such as `blood-firecracker` lives outside this workspace.

Both monitors are full targets. The packages should let someone build a Blood monitor that does what Cloud Hypervisor does, in the way rust-vmm lets Cloud Hypervisor be built, and the same for Firecracker. Cloud Hypervisor is not only a check that the packages are not Firecracker-shaped.

That brings into scope what Cloud Hypervisor's shape needs and Firecracker's does not: PCI and VirtIO over PCI, ACPI tables, MSI and interrupt routing, hotplug of vCPUs and RAM, vhost-user, and a boot through PVH. This list is from knowledge of the project and is confirmed or corrected by the capability matrix, which is built from the two monitors' source.

None of these has a package in the table yet, and neither does seccomp, which both monitors use. Each gets a row when its design is written. The order of work does not change: one vCPU on x86_64 booting Linux comes first.

Keep Linux headers authoritative and study rust-vmm for boundaries and tests. Build a small example as the first consumer of each public API.

Try pure Blood with direct FFI to platform libraries first for every operation. When an experiment shows Blood cannot yet express one, write an ADR that records:

- the operation and the evidence, with the smallest reproducer on the pinned compiler
- the wrapper chosen, Rust or C, and why
- the upstream Blood change that would remove it
- the test that proves the wrapper can be deleted

The set of ADRs is the running answer to what is pure Blood and what is not. Review it on every compiler upgrade.

The initial guest runs one vCPU, uses anonymous RAM and emits the byte `B` on port `0xe9`. The host observes a halt, releases everything and repeats. A separate busy guest tests interruption. A later milestone boots a pinned Linux kernel and initramfs to a serial marker without needing a disk or network.

<!--docz:proposal:end-->

<!--docz:alternatives:start-->
## Alternatives Considered

- **Use an existing VMM through its API.** This is the shortest path to a working sandbox and stays the right choice for deployed workloads meanwhile. It tells us nothing about Blood.
- **Wrap rust-vmm wholesale behind a native library.** This reuses mature device and memory code. Blood becomes a thin caller, and the question of what Blood can implement stays unanswered.
- **Fix the wrapper boundary in this RFC.** A rule from day one is clear, but we lack the evidence for it. Requiring pure Blood could stall on one missing operation. Allowing wrappers freely would hide what Blood can already do.

Deciding wrappers one at a time, in ADRs backed by experiments, keeps both the rule and its exceptions tied to evidence.

<!--docz:alternatives:end-->

<!--docz:risks:start-->
## Risks and Mitigations

| Risk | Impact | Likelihood | Mitigation |
| --- | --- | --- | --- |
| Blood compiler or standard library changes | Rework and invalidated results | High | Pin the compiler. Rerun conformance on upgrades |
| Wrappers accumulate | The stack is Blood in name only | Unknown | One ADR per wrapper with a removal test. Count them at each decision review |
| An upstream gap has no workaround | Dependent packages wait | Unknown | Block only dependent work. Report the gap upstream with the reproducer |
| ABI drift | Incorrect kernel arguments | Unknown | Compare layouts and round trips on upgrades |
| Lost stop request | Worker hangs | Unknown | Test entry races with an external watchdog |
| A design decision fits one machine shape | A consumer cannot use the package | Known for one vCPU and fixed RAM | Keep a matrix of what each consumer needs from each package. Run the experiment before building on the decision |

Defer ARM64, live migration, snapshots, production isolation claims and integration with a control plane. SMP, PCI, ACPI and vhost-user are planned, after the first Linux boot, because both target monitors cannot be built without them. Deferring the work is not deferring the question: the experiments that show whether the ownership design allows more than one vCPU and RAM that grows run early, straight after the first Linux boot, because the packages are built on the answers. ARM64 needs separate register initialization, interrupts, boot conventions and native CI. Blood identifies itself as [early pre-alpha](https://blood-lang.org/). Never use untrusted tenants for these experiments.

Before wider use, review host privileges, descriptor inheritance, input validation, resource limits, process confinement and the response to a guest that refuses to stop. An instruction completing under KVM proves functionality only.

<!--docz:risks:end-->

<!--docz:criteria:start-->
## Success Criteria

The exploration succeeds when every package in scope is classified with evidence: pure Blood, Blood with a recorded wrapper, or blocked on a named upstream gap.

| Decision | Evidence required |
| --- | --- |
| Validate the single-vCPU package set | Reproducible toolchain, exact ABI comparison, correct exits in both build modes, stable RAM ownership, deterministic cleanup |
| Continue with a recorded wrapper | The wrapper passes the same tests as a pure implementation would, and its ADR names the upstream change and removal test |
| Continue with a documented limitation | The affected optional capability fails with an explicit error and its gate stays open |
| Allow managed execution | A busy guest can be interrupted and joined repeatedly without use after unmap or a lost stop request |
| Serve both consumers | A matrix of what Firecracker and Cloud Hypervisor need from each package, with each gap marked as built, planned or a recorded limit. An example that boots a guest without `machine`. A guest that boots in each monitor's shape from the packages: MMIO devices and the Linux boot protocol, and PCI, ACPI and PVH |
| Allow concurrent devices | A reviewed shared-memory contract, ordering evidence and queue stress results |
| Pause affected work | Unexplained ABI mismatch, compiler miscompilation, silent memory corruption or unbounded shutdown |

A missing hardware runner leaves the hardware decision open. A simulation pass cannot close it. See the testing plan in [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md) for exact gates.

### Review questions

- Which wrappers exist, and what upstream change removes each?
- Can a downstream caller misuse a mapping without explicitly entering the unsafe boundary?
- Do repeat runs distinguish a guest failure, a host failure and an unsupported host?
- Is owning the next component worth its maintenance cost compared with using an existing VMM?

<!--docz:criteria:end-->

## Amendments

- **2027-01-01.** Named Firecracker and Cloud Hypervisor as the consumers to measure against, said what a drop-in means, made the `blood-vmm` library a reference composition that no package requires, and moved the experiments for more than one vCPU and for growing RAM forward. Before this the RFC ended at the library and left applications out of scope without saying whom the packages serve. Raised in [issue 24](https://github.com/donaldgifford/blood-vmm/issues/24).
- **2027-01-01, second.** Made Cloud Hypervisor a full target at the package level, where the first amendment left open whether it was a target or a check on the design. PCI, ACPI tables, interrupt routing, hotplug, vhost-user and a PVH boot become planned work. Decided by the owner in [issue 24](https://github.com/donaldgifford/blood-vmm/issues/24).

<!--docz:references:start-->
## References

Record wrapper decisions and other accepted decisions as [ADRs](../adr/README.md). Keep implementation detail in the [runtime design](../design/0001-kvm-ownership-and-execution.md).

[DESIGN-0001](../design/0001-kvm-ownership-and-execution.md) · [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md) · [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md) · [INV-0002](../investigation/0002-evaluate-blood-and-rust-vmm-precedents.md) · [INV-0004](../investigation/0004-adversarially-review-the-initial-documentation-set.md)

<!--docz:references:end-->
