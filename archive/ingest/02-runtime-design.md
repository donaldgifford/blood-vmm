# Runtime design • KVM ownership and execution

[Index](../README.md) · [Validation](04-phase-zero.md) · [Source map](06-prior-work.md)

## Boundaries

The application composes the VM. The Linux adapter owns raw host calls. The KVM package selects requests, checks capabilities, validates results and translates exits. The memory package owns mappings and checked address translation. A device receives a bounded operation. Only the KVM package interprets a run page.

```mermaid
flowchart TD
    A["MicroVM application"] --> M["Machine and slot registry"]
    A --> L["Linux loader"]
    M --> V["vCPU owner"]
    M --> G["Guest memory"]
    V --> K["Typed KVM calls"]
    V --> D["Exit dispatcher"]
    D --> S["Serial model"]
    D --> Q["VirtIO device"]
    Q --> G
    L --> G
    K --> B["Generated UAPI"]
    K --> H["Linux host adapter"]
    G --> H
```

## Proposed contracts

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

Use a small injectable host service for descriptor, mapping and ioctl operations. The real implementation calls libc or reviewed adapters. A scripted implementation returns ordered results, named failure points and a ledger of live resources. Tests assert each expected call was consumed exactly once.

Give each request a descriptor class, argument kind and success rule. Use fixed C prototypes for no argument, scalar, const pointer and writable pointer when direct variadic calls cannot be proven. Zero reserved bytes. Capture errno before any logging or cleanup. Distinguish API values, returned fds including zero, and zero-only success. Check mappings against `MAP_FAILED`. Set close-on-exec during acquisition where available and verify inherited-fd behavior.

Return operation, descriptor kind, optional slot/vCPU ID, errno and failure category. Keep unsupported capability, invalid state, malformed exit, guest shutdown and host syscall failure distinct. Never retry all syscalls blindly. In particular, a retry of `close` can close a reused descriptor on Linux.

## Memory ownership

Guest physical addresses and host addresses are different types. Use half-open regions. For a requested guest range check `gpa >= base`, calculate `delta = gpa - base`, require `delta <= length` and `size <= length - delta` before adding a host address. Reject zero-length registrations, wrapping endpoints, duplicate slots and overlaps. Require host-page alignment for initial RAM and reject cross-region transfers until a segmented API exists.

1. Allocate anonymous writable RAM and initialize the payload before running.
2. Reserve a slot and retain the backing region. Publish the slot only after the kernel accepts it.
3. While registered, prevent resize, release and unrestricted writable slices. Keep initial device access synchronous with the stopped vCPU.
4. Stop and join all users before removing slots. A zero-sized region removes the slot. If removal fails, retain memory until all VM references are demonstrably gone. If ownership is uncertain, terminate the isolated worker process.

Use a separate shared read/write mapping at vCPU fd offset zero. Obtain its length from `KVM_GET_VCPU_MMAP_SIZE`. Validate that all accessed fields fit. The C structure size is a layout measurement, never a mapping length.

## Execution protocol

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

## Thread and teardown protocol

Create and run the vCPU on the same native worker. KVM recommends this for performance. It also simplifies local ownership. CPU pinning is optional. A task scheduler must demonstrate stable native thread identity and progress while another worker blocks.

Publish a stop request with synchronization, then target the worker with a tested signal. A signal-safe handler may set `immediate_exit` when supported. The flag is sampled on entry and cannot by itself wake a running guest. Guard the entry race, clear stale flags before reuse and test early, in-run and repeated notifications. Avoid allocation, locks and logging in the handler. A watchdog outside the VM process enforces a deadline.

Shutdown order is stop new dispatch → finish pending work or mark failed → join workers → release run mappings and vCPU fds → remove slots → release RAM → close VM and KVM handles. Unwind partial construction in reverse acquisition order. Save the first failure and attach cleanup failures separately.

## Extension seams

Start with a synchronous port sink. Add a serial model behind the same bus, then an epoll reactor for asynchronous devices. Use owned event messages between workers. Do not move a borrowed run-page pointer through a channel. Introduce VirtIO-MMIO only once P09 establishes which operations provide device ordering. Volatile access alone provides no inter-thread synchronization.
