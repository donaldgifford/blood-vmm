# RFC 0001 • Build reusable KVM components in Blood

**Status** Proposed · **Scope** Research and development · [Index](../README.md)

## Decision requested

Approve a bounded feasibility effort on Linux x86_64. Build a tiny guest runner, measure the amount of native support Blood requires, and use those results to decide whether to invest in a reusable virtualization library. A production sandbox decision comes later.

## Problem

We want to control how a small VM starts, runs and stops, with the option to use it for short-lived agent workloads. Today we can use an existing VMM for that operational need. What we cannot yet answer is whether Blood can express the Linux interfaces and ownership rules reliably enough to build our own reusable components.

The expensive mistake would be to build a loader, device model and management service before discovering that an optimized build mishandles kernel-written memory or that a busy vCPU cannot be stopped reliably. Phase 0 puts those questions first.

## Who benefits

- A systems developer can create a VM without maintaining local copies of kernel constants.
- A device author can work against checked guest addresses and simulated exits on a workstation without KVM.
- A future runtime integrator can launch a small guest and observe a deterministic shutdown contract. Scheduling, credentials and orchestration remain outside this library.

## Proposal

Use one repository with separate low-level Linux support, generated KVM definitions, typed KVM operations and guest memory management. Build a small example as their first consumer. Keep Linux headers authoritative and study rust-vmm for the boundaries and tests. Permit small reviewed C functions for operations Blood cannot yet express reliably. Record every exception and its removal test.

The initial guest runs one vCPU, uses anonymous RAM and emits the byte `B` on port `0xe9`. The host observes a halt, releases everything and repeats. A separate busy guest tests interruption. A later milestone boots a pinned Linux kernel and initramfs to a serial marker without needing a disk or network.

## Alternatives considered

| Direction | What it buys | What remains unresolved |
| --- | --- | --- |
| Use an existing VMM through its API | Shortest path to a working sandbox | Blood's ability to implement a reusable KVM stack |
| Wrap rust-vmm behind a native library | Reuses mature device and memory code | Another runtime boundary, ownership and build complexity |
| Require pure Blood immediately | Small language footprint | A single missing ABI operation could stall independent work |
| Blood packages with a narrow C boundary | Isolates gaps while testing the language | Requires ABI checks and native code review |

Prefer the last option for research. Keep existing VMMs available for deployed workloads. If C has to own the whole VM lifecycle, revisit the Rust wrapper option before expanding.

## Success and stop conditions

| Decision | Evidence required |
| --- | --- |
| Continue to reusable single-vCPU packages | Reproducible toolchain, exact ABI comparison, correct exits in both build modes, stable RAM ownership, deterministic cleanup |
| Continue with a documented limitation | A small native adapter passes the same tests, or an optional capability remains disabled with an explicit error |
| Allow managed execution | A busy guest can be interrupted and joined repeatedly without use after unmap or a lost stop request |
| Allow concurrent devices | A reviewed shared-memory contract, ordering evidence and queue stress results |
| Pause affected work | Unexplained ABI mismatch, compiler miscompilation, silent memory corruption or unbounded shutdown |

A missing hardware runner leaves the hardware decision open. A simulation pass cannot close it. See the [decision matrix](04-phase-zero.md) for exact gates.

## Scope and longer-term risks

Defer ARM64, SMP, PCI, live migration, snapshots, vhost, production isolation claims and integration with a control plane. ARM64 needs separate register initialization, interrupts, boot conventions and native CI. Blood identifies itself as [early pre-alpha](https://blood-lang.org/). Pin the compiler and rerun conformance on upgrades. Never use untrusted tenants for these experiments.

Before wider use, review host privileges, descriptor inheritance, input validation, resource limits, process confinement and the response to a guest that refuses to stop. An instruction completing under KVM proves functionality only.

## Review questions

1. Which native helpers remain after the optimized tests, and can each be replaced independently?
2. Can a downstream caller misuse a mapping without explicitly entering the unsafe boundary?
3. Do repeat runs distinguish a guest failure, a host failure and an unsupported host?
4. Is owning the next component worth its maintenance cost compared with using an existing VMM?

Record a decision after the experiments. Keep rationale in a decision record and implementation detail in the [runtime design](02-runtime-design.md).
