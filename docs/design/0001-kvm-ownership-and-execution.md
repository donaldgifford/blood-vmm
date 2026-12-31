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
  - [Host boundary](#host-boundary)
  - [Memory ownership](#memory-ownership)
  - [Run mapping](#run-mapping)
  - [Execution protocol](#execution-protocol)
  - [Thread and stop protocol](#thread-and-stop-protocol)
  - [Teardown](#teardown)
  - [Device seams](#device-seams)
- [API / Interface Changes](#api--interface-changes)
- [Data Model](#data-model)
- [Testing Strategy](#testing-strategy)
- [Migration / Rollout Plan](#migration--rollout-plan)
- [Open Questions](#open-questions)
  - [1. Which machine state is shared behind a mutex](#1-which-machine-state-is-shared-behind-a-mutex)
  - [2. Whether the sealed span holds up under guest memory access from a vCPU thread](#2-whether-the-sealed-span-holds-up-under-guest-memory-access-from-a-vcpu-thread)
  - [3. Whether a worker stays on one native thread while it blocks in KVM_RUN](#3-whether-a-worker-stays-on-one-native-thread-while-it-blocks-in-kvm_run)
  - [4. Which stop path is primary](#4-which-stop-path-is-primary)
  - [5. Which host operations need a wrapper](#5-which-host-operations-need-a-wrapper)
- [References](#references)
<!-- markdownlint-restore -->
<!--toc:end-->

<!--docz:overview:start-->
## Overview

This design covers who owns each KVM resource and how a vCPU runs, exits, stops and is torn down. It spans the `vmm_sys`, `kvm`, `vm_memory`, `vm_device` and `machine` packages from [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md).

The `blood-vmm` library composes the machine and its providers. Applications supply policy. Low-level examples can use the packages directly. `vmm_sys` owns raw host calls. `kvm` selects requests, checks capabilities, validates results and translates exits. `vm_memory` owns guest RAM and checked address translation. A device receives a bounded operation. Only `kvm` interprets a run page.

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
    K --> H["vmm_sys host service"]
    G --> H
```

<!--docz:overview:end-->

## Goals and Non-Goals

<!--docz:goals:start-->
### Goals

- Backing RAM outlives every slot registration that refers to it.
- Each exit is answered at most once. Late and duplicate replies are rejected.
- One native worker owns a vCPU from creation to close.
- A busy guest can be stopped and its worker joined within a bound.
- Every acquired resource is released exactly once, including after partial construction.
- A caller can tell a guest failure, a host failure and an unsupported host apart.
- Ownership and exit logic can be tested on a host without KVM.

<!--docz:goals:end-->

<!--docz:non-goals:start-->
### Non-Goals

- Concurrent device access to guest memory. That waits for P09.
- More than one vCPU.
- Live migration, snapshots and ARM64.
- Production isolation claims.
- Deciding which operations are pure Blood. [INV-0005](../investigation/0005-classify-each-package-as-pure-blood-or-wrapped.md) tracks that and ADRs record each wrapper.

<!--docz:non-goals:end-->

<!--docz:background:start-->
## Background

[RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md) sets the scope. [INV-0002](../investigation/0002-evaluate-blood-and-rust-vmm-precedents.md) read the rust-vmm implementation and found two points this design answers directly:

- rust-vmm marks memory registration unsafe and leaves the backing lifetime to the caller. Here installing a slot returns a pin that borrows the RAM, and the compiler refuses to release the RAM while the pin exists.
- rust-vmm returns an exit that borrows the run mapping. Here small payloads are copied into owned events and reply destinations stay private.

Three facts from the [Linux KVM API](https://docs.kernel.org/virt/kvm/api.html) shape the protocol. Port I/O and MMIO complete only when `KVM_RUN` is entered again. `immediate_exit` is sampled at entry and cannot wake a running guest. The run mapping length comes from `KVM_GET_VCPU_MMAP_SIZE`, not from the size of the C structure.

<!--docz:background:end-->

<!--docz:detailed-design:start-->
## Detailed Design

### Host boundary

Use a small injectable host service for descriptor, mapping and ioctl operations. The real implementation uses the Blood standard library or calls libc through explicitly granted symbols. A scripted implementation returns ordered results, named failure points and a ledger of live resources. Tests assert each expected call was consumed exactly once.

Give each request a descriptor class, argument kind and success rule. P01 verifies the Blood declaration for each argument shape: no argument, scalar, const pointer and writable pointer. An unverified shape is never called. If Blood cannot express a shape, record the gap in INV-0005 and decide a wrapper in an ADR. A wrapper sits behind the same host service, so callers do not change when it is added or removed.

Keep the declarations private and expose typed Blood operations. Zero reserved bytes. Capture errno before any logging or cleanup. Distinguish API values, returned descriptors including zero, and zero-only success. Check mappings against `MAP_FAILED`. Set close-on-exec during acquisition where available and verify inherited-descriptor behavior. Never retry all syscalls blindly. A retry of `close` can close a reused descriptor on Linux.

Owners do not call the `extern service` directly, because Blood cannot replace one with a fake. They call an ordinary host service. Its real layer forwards to the private declarations and its fake layer keeps a ledger. Other packages have to name that service in `needs`, so it is public. Each of its operations therefore takes a key with a private field, which only the owning package can build. [P04](../evidence/p04.md) showed that a caller in another package cannot forge the key or call an operation without it.

### Memory ownership

Guest physical addresses and host addresses are different types. Use half-open regions. For a requested guest range check `gpa >= base`, calculate `delta = gpa - base`, require `delta < length` and `size <= length - delta` before adding a host address. Reject zero-length registrations and accesses, wrapping endpoints, duplicate slots and overlaps. Require host-page alignment for initial RAM and reject cross-region transfers until a segmented API exists.

Four packages share the work, as [ADR-0001](../adr/0001-tie-guest-ram-to-kvm-slots-with-borrowed-pins-inside-a-machine.md) decided:

- `vmm_sys` owns the raw mapping. A linear `Mapping` holds a sealed span with the address and length. `kvm` also needs it for the run page.
- `vm_memory` owns guest RAM. A region is a mapping plus guest addressing. It lends windows over the span for checked access and does not depend on `kvm`.
- `kvm` holds no guest RAM. Installing a slot returns a linear `Pin` that borrows the region's mapping. The compiler refuses to move or release that RAM while the pin exists. `kvm` names the mapping by its `vmm_sys` type, so it does not depend on `vm_memory`.
- `machine` is a layer. It declares the RAM, then the VM, then the pins, and a layer releases its state in reverse order. Code under its `provide` calls the machine's service and never holds an owner.
- A vCPU borrows its VM. The kernel keeps a VM and its slots alive while one of its vCPU descriptors is open, so the VM must not be closed first. The machine creates a vCPU, runs it and closes it inside one operation: a layer cannot hold one, because running takes a `mut` borrow, and cannot hand one out, because it borrows layer state. [PKG-03](../evidence/pkg-03.md) has the detail and the kernel check.

The first plan gave `machine` a lease that tied a region to a slot. [P04](../evidence/p04.md) tried a lease that held no borrow. It could be handed to the wrong VM, which leaked its RAM, so P04 moved the RAM into the VM. [P04b](../evidence/p04b.md) then showed that a value with a borrowed view ties RAM to a slot across packages, which keeps the owners apart safely. The alternative it also proved, where the VM owns the RAM and lends views, is the fallback recorded in the ADR.

P04b used stand-ins. [P11](../evidence/p11.md) then built the chain with real owners: a region lends its mapping, a pin borrows it, and 1,000 lifecycles on real KVM left nothing behind. In P11 one linear value holds the VM and its pins, so a pin whose removal failed is ended after that VM closes.

1. Allocate anonymous writable RAM and initialize the payload before running.
2. Install the slot and take the pin. If the kernel refuses, no pin exists and the RAM is released as usual.
3. While a pin exists the RAM cannot be resized, moved or released. Do not hand out unrestricted writable slices. Keep initial device access synchronous with the stopped vCPU.
4. Stop and join all users before removing slots. A zero-sized region removes the slot. `Pin.remove` borrows the VM and gives the pin back if the kernel refuses. A pin that came back ends only through `Pin.discard`, which needs the proof value `Vm.close` returns. So after a failed removal the VM closes first and the RAM is released after it. If ownership is uncertain, terminate the isolated worker process.
5. The RAM is fixed for the life of the machine's `provide`. Slots can change at run time only inside RAM reserved up front, through a reservation type that is not built until hotplug is wanted.

### Run mapping

Use a separate shared read/write mapping at vCPU descriptor offset zero. Obtain its length from `KVM_GET_VCPU_MMAP_SIZE`. Validate that all accessed fields fit. The C structure size is a layout measurement, never a mapping length.

### Execution protocol

```mermaid
stateDiagram-v2
    [*] --> Ready
    Ready --> Running: enter KVM
    Ready --> Stopped: stop requested before entry
    Running --> Running: EINTR and execution still requested
    Running --> Pending: IO or MMIO
    Pending --> Running: supply result and reenter
    Pending --> Draining: stop requested
    Draining --> Stopped: reentry confirms completion
    Draining --> Failed: completion cannot be established
    Running --> Stopped: terminal exit or requested interruption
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
| HLT | Terminal only for the smoke guest after its expected output. A Linux guest may idle |
| Shutdown, fail-entry or internal error | Preserve a bounded diagnostic and stop. Never mistake these for the expected halt |
| EINTR | Inspect the stop flag. Retry only when execution remains requested |
| Unknown reason | Return the numeric reason without interpreting unknown union fields |

I/O and MMIO complete on re-entry. After responding, enter `KVM_RUN` again before reporting consistent state. When stopping with pending work, enter `KVM_RUN` once more with the stop signal pending. KVM completes the pending work and then returns `EINTR`, as [P08](../evidence/p08.md) observed for a port output. If completion cannot be established, fail the run and discard the VM. Never claim a resumable state.

### Thread and stop protocol

Create and run the vCPU on the same native worker. KVM recommends this for performance and it simplifies ownership. CPU pinning is optional. A task scheduler must demonstrate stable native thread identity and progress while another worker blocks.

The stop path is the one [ADR-0002](../adr/0002-stop-a-running-vcpu-with-a-blocked-signal-and-the-kvm-signal.md) decides. No handler is installed.

1. The embedding program blocks the stop signal before any thread starts, so every thread inherits the block.
2. Each vCPU sets the KVM signal mask when it is configured. The signal is then deliverable only inside `KVM_RUN`.
3. To stop, the controller sets an atomic stop flag and then sends the signal to the worker's thread.
4. When `KVM_RUN` returns `EINTR` the worker reads the flag. If it is set the worker stops. If not, it enters again.
5. The worker takes the pending signal after it stops, and before it publishes its thread ID for the next run.

A signal sent before entry is still pending at entry, so there is no entry race to guard. `immediate_exit` is not part of this path. It is sampled on entry and cannot by itself wake a running guest. A watchdog outside the VM process enforces a deadline.

The startup duty in step 1 cannot be checked by the library for threads it did not start. If a thread exists before the block, a stop sent to it kills the process.

### Teardown

Shutdown order is stop new dispatch → finish pending work or mark failed → join workers → release run mappings and vCPU descriptors → remove slots → close the VM → release RAM → close the KVM handle. The machine layer's declaration order fixes the last four steps. Unwind partial construction in reverse acquisition order. Save the first failure and attach cleanup failures separately.

### Device seams

Use owned event messages between workers. Never move a borrowed run-page pointer through a channel. Volatile access alone provides no inter-thread synchronization, so concurrent device access to guest memory stays disabled until P09 establishes which operations provide ordering.

<!--docz:detailed-design:end-->

<!--docz:api-changes:start-->
## API / Interface Changes

Nothing exists yet, so every interface here is new. Names describe behavior. The concrete Blood signatures depend on P01 and P04.

| Owner | Operations | Invariant |
| --- | --- | --- |
| Kvm | open, api_version, check_extension, run_mapping_size, create_vm | Require API 12. Preserve integer capability values, including zero |
| Vm | create_vcpu, install_slot, remove_slot, close | Same address space as creator. One authoritative slot table. Holds the mapping behind every slot. Cannot close while a vCPU exists |
| Region | initialize, copy_in, copy_out | Guest addressing over RAM a VM holds. Stable base and length while the slot exists |
| Machine | load, read, run | Sole coordinator of VM, regions and vCPUs. `run` creates one vCPU, serves it for its whole life and closes it, and each vCPU number is served once. The thread that calls `run` is the worker, so start and join are the caller's fork and join. See [ADR-0003](../adr/0003-serve-each-vcpu-from-one-call-that-a-control-value-steers.md) |
| Vcpu | configure, run_once, respond, finish_pending | Exactly one execution owner. One outstanding exit at most. Borrows its VM |
| Control | pause, resume, stop | Can steer the worker without exposing its descriptor or mutable run page. A pause is acknowledged by the worker before `pause` returns |
| Bus | register_range, dispatch | Reject overlap, overflow and unsupported widths before invoking a device |

| Contract | Package |
| --- | --- |
| Kvm, Vm, Vcpu | `kvm` |
| Region | `vm_memory` |
| Bus and the device interface | `vm_device` |
| Machine, Control, the exit dispatcher | `machine` |
| x86_64 register and CPU setup | A module inside `machine`, so another architecture or host can be added beside it |

`kvm` produces typed exits, sets each vCPU's signal mask and exports the calls that block, send and take the stop signal. `machine` runs the vCPU loop, routes exits to the bus and owns the worker a stop request targets.

Use linear resources where the compiler can enforce consumption. Test early returns and partial creation. Where the type system cannot encode a relationship, keep constructors private and enforce state transitions in the owner. Never permit copying an owning descriptor through a public integer conversion. Since Blood 0.0.22 another package cannot read, write or build through a `priv` field. No public operation may accept a raw descriptor number in any case.

<!--docz:api-changes:end-->

<!--docz:data-model:start-->
## Data Model

| Record | Fields | Held by |
| --- | --- | --- |
| Slot entry | Slot ID, guest range, retained region, registration state | Machine, one table per VM |
| Pending reply | vCPU, exit ID, direction, expected size, private destination | Vcpu, at most one |
| Control state | One word with the wanted state and a request count, the count last acknowledged, worker identity, a wake channel | Control, shared by view with the worker |
| Host error | Operation, descriptor kind, optional slot or vCPU ID, errno, failure category | Returned to the caller |

Failure categories stay distinct: unsupported capability, invalid state, malformed exit, guest shutdown and host syscall failure.

<!--docz:data-model:end-->

<!--docz:testing:start-->
## Testing Strategy

Experiments are specified in [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md).

| Property | Experiment |
| --- | --- |
| Call shapes and errno | P01 |
| Mapping stability and single release | P03 |
| Descriptor and slot ownership, partial construction | P04 |
| Malformed exits, stale and duplicate replies | P06 |
| Completion on re-entry with a real guest | P07 |
| Stop races and worker identity | P08 |
| Repeated lifecycle and injected failures | P11 |

The scripted host service carries P04, P06 and the simulated half of P11 on hosts without KVM.

<!--docz:testing:end-->

<!--docz:rollout:start-->
## Migration / Rollout Plan

There is nothing to migrate. Capabilities arrive in this order, each behind its gate:

1. A synchronous port sink, enough for the P07 guest.
2. A serial model behind the same bus.
3. An epoll reactor for asynchronous devices, after P10.
4. VirtIO-MMIO, only once P09 establishes which operations provide device ordering.

<!--docz:rollout:end-->

<!--docz:open-questions:start-->
## Open Questions

Each question has lettered options. A recommendation is marked where the evidence supports one. Questions 4 and 5 are resolved.

### 1. Which machine state is shared behind a mutex

A layer's operations cannot change plain layer state. Does a `Shared<Mutex<T>>` cost anything on the exit path?

- a. Only state that a second thread touches goes behind a mutex. Everything else stays in owners whose operations take a view.
- b. All mutable machine state goes behind one `Shared<Mutex<T>>`.
- c. Measure a mutex on the exit path first, then choose.

### 2. Whether the sealed span holds up under guest memory access from a vCPU thread

P04b translated addresses from a pool task. [P11](../evidence/p11.md) loaded guest code through the mapping on a worker. Neither read or wrote through a window while a guest ran.

- a. Keep the sealed span and test it in `vm_memory` with reads and writes from a vCPU worker. *(recommendation)*
- b. Fall back to variant B of [ADR-0001](../adr/0001-tie-guest-ram-to-kvm-slots-with-borrowed-pins-inside-a-machine.md), where the VM owns the RAM and lends views.

### 3. Whether a worker stays on one native thread while it blocks in `KVM_RUN`

[P08](../evidence/p08.md) saw no worker change threads in 2,004 trials on the task pool. Nothing in Blood promises it.

- a. Use the task pool and compare the thread ID before each entry, failing the run if it changed.
- b. Give each vCPU a dedicated native thread through FFI.
- c. Ask upstream Blood for a task that is pinned to its thread.

### 4. Which stop path is primary

> **Resolved 2026-12-30: (a)** by [ADR-0002](../adr/0002-stop-a-running-vcpu-with-a-blocked-signal-and-the-kvm-signal.md). P08 and P11 proved the mask path in Blood. The handler path was not tried.

- a. A signal that stays blocked in every thread and is unblocked only inside `KVM_RUN` by `KVM_SET_SIGNAL_MASK`.
- b. A signal handler that sets `immediate_exit`. It needs state a handler can reach, and Blood has no mutable globals.

### 5. Which host operations need a wrapper

> **Resolved 2026-12-30: (a)**. The answer is kept per capability, not in this design.

- a. Track each capability in [INV-0005](../investigation/0005-classify-each-package-as-pure-blood-or-wrapped.md) and decide each wrapper in its own ADR.
- b. Decide the wrappers in this design.

<!--docz:open-questions:end-->

<!--docz:references:start-->
## References

[RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md) · [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md) · [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md) · [INV-0002](../investigation/0002-evaluate-blood-and-rust-vmm-precedents.md) · [INV-0004](../investigation/0004-adversarially-review-the-initial-documentation-set.md) · [INV-0005](../investigation/0005-classify-each-package-as-pure-blood-or-wrapped.md)

<!--docz:references:end-->
