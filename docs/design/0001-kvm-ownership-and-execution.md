---
id: DESIGN-0001
title: "KVM ownership and execution"
status: Draft
author: Donald Gifford
created: 2026-12-24
---

<!-- markdownlint-disable-file MD025 MD041 -->

# DESIGN-0001: KVM ownership and execution

<!--toc:start-->
<!-- markdownlint-capture -->
<!-- markdownlint-disable MD013 -->
- [Overview](#overview)
- [Goals and Non-Goals](#goals-and-non-goals)
  - [Goals](#goals)
  - [Non-Goals](#non-goals)
- [Background](#background)
- [Detailed Design](#detailed-design)
  - [Memory ownership](#memory-ownership)
  - [Execution protocol](#execution-protocol)
  - [Thread and teardown protocol](#thread-and-teardown-protocol)
- [API / Interface Changes](#api--interface-changes)
  - [Host boundary](#host-boundary)
- [Data Model](#data-model)
- [Testing Strategy](#testing-strategy)
- [Migration / Rollout Plan](#migration--rollout-plan)
- [Open Questions](#open-questions)
- [References](#references)
<!-- markdownlint-restore -->
<!--toc:end-->

<!--docz:overview:start-->
## Overview

The future `blood-vmm` library composes the machine and providers. Applications supply policy. Low-level examples can use the packages directly. The Blood `vmm_sys` package owns raw host calls. The KVM package selects requests, checks capabilities, validates results and translates exits. The memory package owns mappings and checked address translation. A device receives a bounded operation. Only the KVM package interprets a run page.

```mermaid
flowchart TD
    A["Downstream application"] --> BVM["blood-vmm library"]
    BVM --> M["Machine and slot registry"]
    BVM --> L["Linux loader"]
    M --> V["vCPU owner"]
    M --> G["Guest memory"]
    V --> K["Typed KVM calls"]
    V --> D["Exit dispatcher"]
    D --> S["Serial model"]
    D --> Q["VirtIO device"]
    Q --> G
    L --> G
    K --> B["Generated UAPI"]
    K --> H["vmm_sys · Blood platform FFI"]
    G --> H
```

<!--docz:overview:end-->

## Goals and Non-Goals

<!--docz:goals:start-->
### Goals

- Keep RAM alive through registration and finish each reply exactly once.

<!--docz:goals:end-->

<!--docz:non-goals:start-->
### Non-Goals

- Concurrent device access and live migration are deferred.

<!--docz:non-goals:end-->

<!--docz:background:start-->
## Background

[RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md) · [INV-0002](../investigation/0002-evaluate-blood-and-rust-vmm-precedents.md)

<!--docz:background:end-->

<!--docz:detailed-design:start-->
## Detailed Design

### Memory ownership

Guest physical addresses and host addresses are different types. Use half-open regions. For a requested guest range check `gpa >= base`, calculate `delta = gpa - base`, require `delta <= length` and `size <= length - delta` before adding a host address. Reject zero-length registrations, wrapping endpoints, duplicate slots and overlaps. Require host-page alignment for initial RAM and reject cross-region transfers until a segmented API exists.

1. Allocate anonymous writable RAM and initialize the payload before running.
2. Reserve a slot and retain the backing region. Publish the slot only after the kernel accepts it.
3. While registered, prevent resize, release and unrestricted writable slices. Keep initial device access synchronous with the stopped vCPU.
4. Stop and join all users before removing slots. A zero-sized region removes the slot. If removal fails, retain memory until all VM references are demonstrably gone. If ownership is uncertain, terminate the isolated worker process.

Use a separate shared read/write mapping at vCPU fd offset zero. Obtain its length from `KVM_GET_VCPU_MMAP_SIZE`. Validate that all accessed fields fit. The C structure size is a layout measurement, never a mapping length.

### Execution protocol

```mermaid
stateDiagram-v2
    [*] --> Ready
    Ready --> Running: enter KVM
    Running --> Pending: IO or MMIO
    Pending --> Running: supply result and reenter
    Pending --> Draining: stop requested
    Draining --> Stopped: completion confirmed
    Running --> Stopped: halt or requested interruption
    Running --> Failed: unexpected exit
    Pending --> Failed: invalid payload
    Stopped --> [*]
    Failed --> [*]
```

After a successful run, inspect the discriminator before the union. On syscall failure, ignore stale exit bytes. Copy small output data into an owned event. For input, keep the destination private, validate the reply size and associate it with a monotonically increasing exit ID. Reject late or duplicated responses.

| Case | Handling |
| --- | --- |
| Port I/O | Validate direction, width 1/2/4, positive count, checked product, offset and remaining mapped bytes. Enforce a configured transfer cap |
| MMIO | Validate length 1–8, read/write flag and address range. Copy exactly the inline payload length |
| HLT | Terminal success only for the smoke guest after its expected output. A Linux guest may idle |
| Shutdown, fail-entry or internal error | Preserve a bounded diagnostic and stop the test. Never mistake these for the expected halt |
| EINTR | Inspect the stop flag. Retry only when execution remains requested |
| Unknown reason | Return the numeric reason without interpreting unknown union fields |

I/O and MMIO complete on re-entry. After responding, enter `KVM_RUN` again before reporting consistent state. When stopping with pending work, use the documented pending-signal or supported immediate-exit completion path. If completion cannot be established, fail the run and discard the VM. Never claim a resumable state.

### Thread and teardown protocol

Create and run the vCPU on the same native worker. KVM recommends this for performance. It also simplifies local ownership. CPU pinning is optional. A task scheduler must demonstrate stable native thread identity and progress while another worker blocks.

Publish a stop request with synchronization, then target the worker with a tested signal. Require P08 to prove signal safety in Blood before allowing the handler to set `immediate_exit` when supported. The flag is sampled on entry and cannot by itself wake a running guest. Guard the entry race, clear stale flags before reuse and test early, in-run and repeated notifications. Avoid allocation, locks and logging in the handler. A watchdog outside the VM process enforces a deadline.

Shutdown order is stop new dispatch → finish pending work or mark failed → join workers → release run mappings and vCPU fds → remove slots → release RAM → close VM and KVM handles. Unwind partial construction in reverse acquisition order. Save the first failure and attach cleanup failures separately.

<!--docz:detailed-design:end-->

<!--docz:api-changes:start-->
## API / Interface Changes

Names describe behavior. The concrete Blood signatures depend on P01 and P04.

| Owner | Operations | Invariant |
| --- | --- | --- |
| Kvm | open, api_version, check_extension, run_mapping_size, create_vm | Require API 12. Preserve integer capability values, including zero |
| Vm | create_vcpu, install_slot, remove_slot | Same address space as creator. One authoritative slot table |
| Region | allocate, initialize, copy_in, copy_out, release | Stable base and length until all registrations and accesses end |
| Machine | attach_region, start, request_stop, join, close | Sole coordinator of VM, memory leases and worker handles |
| Vcpu | configure, run_once, respond, finish_pending | Exactly one execution owner. One outstanding exit at most |
| StopHandle | request_stop | Can notify the worker without exposing its fd or mutable run page |
| Bus | register_range, dispatch | Reject overlap, overflow and unsupported widths before invoking a device |

Use linear resources where the compiler can enforce consumption. Test early returns and partial creation. Where the type system cannot encode a relationship, keep constructors private and enforce state transitions in the owner. Never permit copying an owning descriptor through a public integer conversion.

### Host boundary

Use a small injectable host service for descriptor, mapping and ioctl operations. The Blood implementation uses the standard library or calls libc directly through explicitly granted symbols. A scripted implementation returns ordered results, named failure points and a ledger of live resources. Tests assert each expected call was consumed exactly once.

Give each request a descriptor class, argument kind and success rule. Verify Blood declarations for no argument, scalar, const pointer and writable pointer in P01. Block unverified shapes. Keep the declarations private and expose typed Blood operations. Zero reserved bytes. Capture errno before any logging or cleanup. Distinguish API values, returned fds including zero, and zero-only success. Check mappings against `MAP_FAILED`. Set close-on-exec during acquisition where available and verify inherited-fd behavior.

Return operation, descriptor kind, optional slot/vCPU ID, errno and failure category. Keep unsupported capability, invalid state, malformed exit, guest shutdown and host syscall failure distinct. Never retry all syscalls blindly. In particular, a retry of `close` can close a reused descriptor on Linux.

<!--docz:api-changes:end-->

<!--docz:data-model:start-->
## Data Model

Track slot ID, guest range, retained region and registration state per VM. Pair every pending response with its vCPU and exit ID.

<!--docz:data-model:end-->

<!--docz:testing:start-->
## Testing Strategy

Use P03–P04 for ownership, P06 for malformed exits, P07–P08 for re-entry and stop races, and P11 for cleanup.

<!--docz:testing:end-->

<!--docz:rollout:start-->
## Migration / Rollout Plan

Start with a synchronous port sink. Add a serial model behind the same bus, then an epoll reactor for asynchronous devices. Use owned event messages between workers. Do not move a borrowed run-page pointer through a channel. Introduce VirtIO-MMIO only once P09 establishes which operations provide device ordering. Volatile access alone provides no inter-thread synchronization.

<!--docz:rollout:end-->

<!--docz:open-questions:start-->
## Open Questions

Can Blood enforce slot leases across packages and keep the worker on one native thread?

<!--docz:open-questions:end-->

<!--docz:references:start-->
## References

[DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md) · [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md) · [INV-0002](../investigation/0002-evaluate-blood-and-rust-vmm-precedents.md)

<!--docz:references:end-->
