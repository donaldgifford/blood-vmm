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
- [Alternatives Considered](#alternatives-considered)
- [Risks and Mitigations](#risks-and-mitigations)
- [Success Criteria](#success-criteria)
  - [Review questions](#review-questions)
- [References](#references)
<!-- markdownlint-restore -->
<!--toc:end-->

<!--docz:summary:start-->
## Summary

Build independently usable Linux x86_64 packages in Blood. Validate them with small integration examples, then compose them into the `blood-vmm` library. A future application such as `blood-firecracker` can choose startup policy, configuration and a management interface.

<!--docz:summary:end-->

<!--docz:problem:start-->
## Problem Statement

We want to control how a small VM starts, runs and stops, with the option to use it for short-lived agent workloads. Today we can use an existing VMM for that operational need. What we cannot yet answer is whether Blood can express the Linux interfaces and ownership rules reliably enough to build our own reusable components.

The expensive mistake would be to build a loader, device model and management service before discovering that an optimized build mishandles kernel-written memory or that a busy vCPU cannot be stopped reliably. Phase 0 puts those questions first.

### Who benefits

- A systems developer can create a VM without maintaining local copies of kernel constants.
- A device author can work against checked guest addresses and simulated exits on a workstation without KVM.
- A future runtime integrator can launch a small guest and observe a deterministic shutdown contract. Scheduling, credentials and orchestration remain outside this library.

<!--docz:problem:end-->

<!--docz:proposal:start-->
## Proposed Solution

Use one repository with separate low-level Linux support, generated KVM definitions, typed KVM operations and guest memory management. Build a small example as their first consumer. Keep Linux headers authoritative and study rust-vmm for the boundaries and tests. Write all packages, generated bindings, examples and runtime logic in Blood. Use public Blood APIs and direct FFI to platform libraries such as libc. Exclude project-maintained foreign implementations, including small shims, and dependencies on other virtualization stacks.

Use C only for development-time verification against Linux headers and independent reference behavior. Consumers build from checked-in Blood declarations. Keep probes out of the package build and link graph.

If an operation fails, isolate the smallest reproducer on the pinned compiler. Check supported Blood alternatives first. A confirmed language or standard-library gap blocks only dependent work. Evaluate an upstream change at that point and rerun the affected tests before enabling the operation.

The initial guest runs one vCPU, uses anonymous RAM and emits the byte `B` on port `0xe9`. The host observes a halt, releases everything and repeats. A separate busy guest tests interruption. A later milestone boots a pinned Linux kernel and initramfs to a serial marker without needing a disk or network.

<!--docz:proposal:end-->

<!--docz:alternatives:start-->
## Alternatives Considered

- Choose Blood packages with direct platform FFI so each package can be tested and consumed independently.

| Direction | What it buys | What remains unresolved |
| --- | --- | --- |
| Use an existing VMM through its API | Shortest path to a working sandbox | Blood's ability to implement a reusable KVM stack |
| Wrap rust-vmm behind a native library | Reuses mature device and memory code | Another runtime boundary, ownership and build complexity |
| Maintain C helpers | Can cover a missing language feature | Adds a second implementation language and build dependency |

Keep existing VMMs available for deployed workloads while the package APIs mature.

<!--docz:alternatives:end-->

<!--docz:risks:start-->
## Risks and Mitigations

| Risk | Impact | Likelihood | Mitigation |
| --- | --- | --- | --- |
| ABI drift | Incorrect kernel arguments | Unknown | Compare layouts and round trips on upgrades |
| Lost stop request | Worker hangs | Unknown | Test entry races with an external watchdog |

Defer ARM64, SMP, PCI, live migration, snapshots, vhost, production isolation claims and integration with a control plane. ARM64 needs separate register initialization, interrupts, boot conventions and native CI. Blood identifies itself as [early pre-alpha](https://blood-lang.org/). Pin the compiler and rerun conformance on upgrades. Never use untrusted tenants for these experiments.

Before wider use, review host privileges, descriptor inheritance, input validation, resource limits, process confinement and the response to a guest that refuses to stop. An instruction completing under KVM proves functionality only.

<!--docz:risks:end-->

<!--docz:criteria:start-->
## Success Criteria

| Decision | Evidence required |
| --- | --- |
| Validate the single-vCPU package set | Reproducible toolchain, exact ABI comparison, correct exits in both build modes, stable RAM ownership, deterministic cleanup |
| Continue with a documented limitation | Disable the affected optional capability with an explicit error and keep its gate open |
| Allow managed execution | A busy guest can be interrupted and joined repeatedly without use after unmap or a lost stop request |
| Allow concurrent devices | A reviewed shared-memory contract, ordering evidence and queue stress results |
| Pause affected work | Unexplained ABI mismatch, compiler miscompilation, silent memory corruption or unbounded shutdown |

A missing hardware runner leaves the hardware decision open. A simulation pass cannot close it. See the [decision matrix](../impl/0001-phase-0-feasibility-experiments.md) for exact gates.

### Review questions

- Can a fresh consumer build each public package without compiling or linking verification code?
- Can a downstream caller misuse a mapping without explicitly entering the unsafe boundary?
- Do repeat runs distinguish a guest failure, a host failure and an unsupported host?
- Is owning the next component worth its maintenance cost compared with using an existing VMM?

<!--docz:criteria:end-->

<!--docz:references:start-->
## References

Record a decision after the experiments. Keep rationale in a decision record and implementation detail in the [runtime design](../design/0001-kvm-ownership-and-execution.md).

[DESIGN-0001](../design/0001-kvm-ownership-and-execution.md) · [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md) · [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md) · [INV-0002](../investigation/0002-evaluate-blood-and-rust-vmm-precedents.md)

<!--docz:references:end-->
