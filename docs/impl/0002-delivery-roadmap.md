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
  - [Phase 1: Feasibility review units](#phase-1-feasibility-review-units)
    - [Tasks](#tasks)
    - [Success Criteria](#success-criteria)
  - [Phase 2: Reusable packages and Linux boot](#phase-2-reusable-packages-and-linux-boot)
    - [Tasks](#tasks-1)
    - [Success Criteria](#success-criteria-1)
  - [Phase 3: Devices and expansion](#phase-3-devices-and-expansion)
    - [Tasks](#tasks-2)
    - [Success Criteria](#success-criteria-2)
- [File Changes](#file-changes)
- [Testing Plan](#testing-plan)
  - [Linux boot integration contract](#linux-boot-integration-contract)
  - [VirtIO integration contract](#virtio-integration-contract)
  - [Decision reviews](#decision-reviews)
- [Dependencies](#dependencies)
- [References](#references)
<!-- markdownlint-restore -->
<!--toc:end-->

<!--docz:objective:start-->
## Objective

**Implements:** [RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md) · [DESIGN-0001](../design/0001-kvm-ownership-and-execution.md) · [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md)

Deliver independently testable Blood packages before composing the `blood-vmm` library. The experiments below validate each package as it develops. The guest examples are integration tests.

<!--docz:objective:end-->

<!--docz:scope:start-->
## Scope

<!--docz:in-scope:start-->
### In Scope

- For one developer, use P00 → P01 → P02 → P05 → P03 → P04 → P06 → P07 → normal P11 → P08 → full P11 → P09 → P10. Get an early hardware result before spending time on a full binding generator. For several contributors, use the dependencies below. The first guest needs neither the reactor nor the queue memory model.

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

<!--docz:in-scope:end-->

<!--docz:out-of-scope:start-->
### Out of Scope

- Application development, including a future `blood-firecracker`, calendar commitments and production deployment.

<!--docz:out-of-scope:end-->
<!--docz:scope:end-->

## Implementation Phases

Use the prerequisites below to schedule independent work. Check tasks only when evidence is available.

---

<!--docz:phase:start-->
### Phase 1: Feasibility review units

<!--docz:tasks:start-->
#### Tasks

- [ ] Run P00 and build the C reference.
- [ ] Collect the gate decisions in [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md).

| Review unit | Can begin | Deliverable and merge check |
| --- | --- | --- |
| 01 • Foundation | Immediately | Minimal multi-package build, CI profiles and evidence format. P00 passes |
| 02 • C reference | Immediately | Reproducible header report and guest reference source. Validate payload independently |
| 03 • Host boundary | After 01 | P01 comparison, `vmm_sys` and explicit platform symbol grants |
| 04 • ABI subset | Alongside 03 after 02 | P02 final round trip after 03. Commit a small reviewed `kvm_bindings` subset |
| 05 • Ownership | After 01 | Design fake ledger early. Integrate P03 and P04 into `vm_memory` and the slot owner after 03 |
| 06 • Exit protocol | After 01 | Synthetic P06 corpus, then layout-specific tests after 04 |
| 07 • KVM smoke | After 03 and request subset of 04 | Test `kvm` with P05, separating host and implementation errors |
| 08 • First guest | After 04–07 | P07 reference parity and P11 normal cycles |
| 09 • Cancellation | Prototype after 01 | P08 real integration after 08, then P11 mixed lifecycle |
| 10 • Memory ordering | After P03 | P09 reviewed contract and evidence |
| 11 • Reactor | After 05 | P10 independent wakeup and cleanup tests |

Numbers identify review units. They do not force a merge queue. A single owner should coordinate changes to the generated ABI manifest. Other branches consume a checked-in fixture version until the next agreed update.

<!--docz:tasks:end-->

<!--docz:criteria:start-->
#### Success Criteria

Each promoted component has a passing gate and reviewed evidence.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->
### Phase 2: Reusable packages and Linux boot

<!--docz:tasks:start-->
#### Tasks

- [ ] Test `vmm_sys` and `kvm_bindings` independently, then `kvm` and `vm_memory`.
- [ ] Build the guest using public packages with no foreign helper code.
- [ ] Add the machine owner, allocator, serial model and Linux loader with individual examples.
- [ ] Demonstrate managed stop and serial output.
- [ ] Boot to the pinned userspace marker.

<!--docz:tasks:end-->

<!--docz:criteria:start-->
#### Success Criteria

Meet the demonstrations for roadmap phases 1–3 below.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->
### Phase 3: Devices and expansion

<!--docz:tasks:start-->
#### Tasks

- [ ] Validate a split queue and read-only block device.
- [ ] Compose `blood-vmm` and exercise its public lifecycle API from a separate Blood example.
- [ ] Review each proposed extension separately.

<!--docz:tasks:end-->

<!--docz:criteria:start-->
#### Success Criteria

Meet the applicable demonstrations for roadmap phases 4–6 below.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:file-changes:start-->
## File Changes

| File | Action | Description |
| --- | --- | --- |
| `pkg/` | Create | Implement and test the low-level packages |
| `examples/` | Create | Prove each public API |
| `pkg/blood_vmm/` | Create | Compose validated packages into a library |

Follow the package map in [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md). Add examples with their first public APIs.

<!--docz:file-changes:end-->

<!--docz:testing:start-->
## Testing Plan

| Phase | Build and dependency | Demonstration required |
| --- | --- | --- |
| 0 • Validate | Experiments above | Record PASS, FAIL or BLOCKED per gate with evidence |
| 1 • Foundation | Start vmm_sys and kvm_bindings during validation. Build kvm and vm_memory in parallel, then machine | Independent package tests and a public API guest example passing P07 and normal P11 |
| 2 • Manage | Worker lifecycle after managed gate. Independently build serial model and address allocator | Stop a busy guest, route serial output and reject overlapping resources |
| 3 • Boot Linux | Loader and x86 machine setup in parallel against a frozen memory map | Pinned kernel and initramfs print a unique userspace marker over COM1 and request shutdown |
| 4 • Devices | Reactor after P10, queue after P09 and memory package, then VirtIO-MMIO transport and block | Read a known block from a disposable read-only image and reject malformed chains |
| 5 • blood-vmm | Compose machine, loader and selected devices into a library | A downstream example uses the public API for repeatable cold start, bounded stop and error reporting with no residual resources |
| 6 • Expansion | Evaluate SMP, ARM64, snapshots, vhost and process confinement separately | New capability matrix and native tests for each accepted extension |

### Linux boot integration contract

Start with a fixed x86 boot protocol and one known kernel build. Pin the image, initramfs, command line and checksums. Agree on RAM ranges for boot parameters, command line, kernel, stack, page tables if needed and initramfs. The loader validates image bounds before writing. The machine team owns CPU mode, supported CPUID policy, interrupt and timer setup. The serial team handles register behavior needed by the chosen console. Use a tiny init that writes a unique marker and powers off. Report the last boot stage on timeout. Avoid making disk, network or a full device manager prerequisites.

### VirtIO integration contract

Begin with a split queue, one queue pair of producer and consumer roles, a fixed maximum size and no optional features. Test descriptor bounds, chain limits, loops, alignment, index wrap, read/write direction, reset and notification ordering against synthetic memory. Start with a synchronous backend. Add notifications and interrupt injection only after queue correctness. Keep network access disabled for the disk demonstration.

### Decision reviews

After P07, review whether ABI coverage is sufficient to automate generation. After P11, review the actual unsafe surface, stop latency distribution, failure traces and maintenance cost. Before enabling devices, require the memory review and transport ordering tests. Before any untrusted workload, schedule a separate isolation assessment. No timeline estimate assumes a particular contributor count or host availability.

<!--docz:testing:end-->

<!--docz:dependencies:start-->
## Dependencies

| Track | First work | Follow-on | Handoff |
| --- | --- | --- | --- |
| A • ABI and KVM | C oracle, host call comparison, request subset | VM and register operations | Versioned ABI report and valid VM handle |
| B • Memory and lifetime | Fake resource ledger, mappings and leases | Shared-memory review and allocator | Stable RAM and safe teardown |
| C • Execution | Exit fixtures and thread experiments | Guest loop and busy-stop tests | Exit protocol and joined workers |
| D • Conformance | Toolchain, C reference and hardware runner | Failure matrix, reactor and stress | Independent transcripts and regression evidence |

With two people, combine A with D and B with C. Agree first on a host error record, mapping length units, normalized exit format, owner graph and fixture revision. Use a single VM process per hardware test until parallel job isolation is proven. With no hardware access, progress on P00–P04, P06, preliminary P08, P09, P10 and simulated P11. Keep live acceptance pending.

<!--docz:dependencies:end-->

<!--docz:references:start-->
## References

[DESIGN-0001](../design/0001-kvm-ownership-and-execution.md) · [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md) · [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md)

<!--docz:references:end-->
