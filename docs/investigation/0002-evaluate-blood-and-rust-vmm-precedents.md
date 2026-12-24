---
id: INV-0002
title: "Evaluate Blood and rust-vmm precedents"
status: Concluded
author: Donald Gifford
created: 2026-12-24
---

<!-- markdownlint-disable-file MD025 MD041 -->

# INV-0002: Evaluate Blood and rust-vmm precedents

<!--toc:start-->
<!-- markdownlint-capture -->
<!-- markdownlint-disable MD013 -->
- [Question](#question)
- [Hypothesis](#hypothesis)
- [Context](#context)
- [Approach](#approach)
- [Environment](#environment)
- [Findings](#findings)
  - [Three examples to reproduce](#three-examples-to-reproduce)
  - [Blood evidence and unresolved questions](#blood-evidence-and-unresolved-questions)
  - [External package check](#external-package-check)
- [Conclusion](#conclusion)
- [Recommendation](#recommendation)
- [References](#references)
<!-- markdownlint-restore -->
<!--toc:end-->

<!--docz:question:start-->
## Question

Which upstream interfaces justify the proposed package boundaries?

<!--docz:question:end-->

<!--docz:hypothesis:start-->
## Hypothesis

Descriptor classes and memory lifetimes can guide the Blood design while the FFI and concurrency contracts need independent tests.

<!--docz:hypothesis:end-->

<!--docz:context:start-->
## Context

**Triggered by:** [RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md)

Use the [Linux KVM API](https://docs.kernel.org/virt/kvm/api.html) as the contract. Use [rust-vmm/kvm](https://github.com/rust-vmm/kvm) as the implementation reference. The [former standalone bindings repository](https://github.com/rust-vmm/kvm-bindings) records the transfer in November 2024. Both crates now live together. This makes their joint changes easier to study.

<!--docz:context:end-->

<!--docz:approach:start-->
## Approach

Inspect each linked source at the commit in its URL. Short hashes identify file blobs. Recheck on compiler or UAPI upgrades.

<!--docz:approach:end-->

<!--docz:environment:start-->
## Environment

| Component | Version / Value |
| --- | --- |
| Source | Five shallow Git checkouts |

Source review on 2026-12-24. The local Blood binary differs from the source snapshot. See [INV-0001](../investigation/0001-prepare-blood-vmm-for-phase-0.md).

<!--docz:environment:end-->

<!--docz:findings:start-->
## Findings

| Read in order | Observation | Blood adaptation |
| --- | --- | --- |
| [Bindings overview](https://github.com/rust-vmm/kvm/blob/668b30b650c7032efcd1c3c82c065bd44036bea9/kvm-bindings/README.md) · 0319e8ac | Generated declarations correspond to a selected header version | Record the UAPI revision separately from host capabilities |
| [x86_64 output](https://github.com/rust-vmm/kvm/blob/668b30b650c7032efcd1c3c82c065bd44036bea9/kvm-bindings/src/x86_64/bindings.rs) · de4a13c6 | Bindgen emits C layouts, including anonymous unions | Generate only the exercised subset and validate against target C |
| [Flexible arrays](https://github.com/rust-vmm/kvm/blob/668b30b650c7032efcd1c3c82c065bd44036bea9/kvm-bindings/src/x86_64/fam_wrappers.rs) · 51e09413 | Variable-length structures get explicit wrappers | Defer CPUID and MSR lists until needed. Check header plus count times stride and cap allocations |
| [Linux ioctl helpers](https://github.com/rust-vmm/vmm-sys-util/blob/273e5d4a2e2db0c75684bc91a804b32e37a8874c/src/linux/ioctl.rs) · 5c27918c | Low-level helpers distinguish value and pointer forms | Keep the argument shape explicit in each host operation |
| [KVM request definitions](https://github.com/rust-vmm/kvm/blob/668b30b650c7032efcd1c3c82c065bd44036bea9/kvm-ioctls/src/kvm_ioctls.rs) · af802307 | Request definitions live separately from high-level methods | Check every request against compiled C macros |
| [System handle](https://github.com/rust-vmm/kvm/blob/668b30b650c7032efcd1c3c82c065bd44036bea9/kvm-ioctls/src/ioctls/system.rs) · 981f29fc | System-level operations query capabilities and create VMs | Preserve numeric capability results and distinguish returned descriptors |
| [VM handle](https://github.com/rust-vmm/kvm/blob/668b30b650c7032efcd1c3c82c065bd44036bea9/kvm-ioctls/src/ioctls/vm.rs) · 6c612399 | Memory registration is unsafe because the caller controls the backing memory | Keep the mapping alive through a machine-owned slot lease |
| [vCPU handle](https://github.com/rust-vmm/kvm/blob/668b30b650c7032efcd1c3c82c065bd44036bea9/kvm-ioctls/src/ioctls/vcpu.rs) · 651cc368 | The run method returns an exit tied to the mutable vCPU borrow | Initially copy small payloads and keep response destinations private. Test stale replies |
| [Guest memory](https://github.com/rust-vmm/vm-memory/blob/4837300812be77e9071b3cf0abeaa6c8390a6431/src/guest_memory.rs) · 1271d793 | Guest addressing and region access are separate abstractions | Keep address math testable without opening KVM |
| [Volatile memory](https://github.com/rust-vmm/vm-memory/blob/4837300812be77e9071b3cf0abeaa6c8390a6431/src/volatile_memory.rs) · 9229d6c5 | External mutation requires careful access rules | Review Blood aliasing and synchronization independently |
| [VirtIO queue](https://github.com/rust-vmm/vm-virtio/blob/87bf424736548126983c278b0d49a7b061e38b12/virtio-queue/src/queue.rs) · a235136d | Queue state and notifications can be tested separately from devices | Build queue fixtures before integrating disk or networking |

### Three examples to reproduce

1. **Descriptor classes.** Starting from the [Rust crate example](https://docs.rs/kvm-ioctls/latest/kvm_ioctls/), trace which fd receives each operation. Mark every return as a value, a status or a new owner. Convert this table into scripted-host expectations, then confirm them live in P05 and P07.
2. **Exit lifetime.** Follow the Rust I/O branch from the exit discriminator to the data offset. In Blood, force a second exit before attempting to answer the first token. The stale reply must fail without touching the current run area.
3. **Registration safety.** Trace the safety comment around registering a memory region. Try to drop the backing mapping while the VM slot survives. Require compile rejection or a tested owner check.

For optional differential testing, run an independent Rust example with the same five guest bytes, RAM layout and CPU state as P07. Compare API version, exit order, port, width, count, payload and termination. Exclude host addresses, descriptors and timings. Investigate differences against the kernel contract. Keep Rust optional for normal Blood builds.

### Blood evidence and unresolved questions

| Evidence | What it establishes | What still needs testing |
| --- | --- | --- |
| [FFI guide](https://github.com/anomalyco/blood/blob/bf8a1b9cafed283b954815a106e3795620f32650/docs/guide/ffi.md) · 9f46dee1 | External services, symbol grants, C source builds, pointer conventions and C layout declarations | Nested UAPI layout, variadic lowering, signal-safe entry and release builds |
| [OS declarations](https://github.com/anomalyco/blood/blob/bf8a1b9cafed283b954815a106e3795620f32650/std/os.blood) · 4c5d774e | Existing ioctl uses a mutable SockValue | General scalar and arbitrary structure forms need validation |
| [Performance implementation](https://github.com/anomalyco/blood/blob/bf8a1b9cafed283b954815a106e3795620f32650/std/perf.blood) · f11f5597 | Private shared writable mapping and runtime atomic operations have a working design precedent | Public access to mapped memory and ordering guarantees need separate evidence |
| [Poll declarations](https://github.com/anomalyco/blood/blob/bf8a1b9cafed283b954815a106e3795620f32650/std/os/poll.blood) · c9962215 | Linux epoll and eventfd declarations exist | Shutdown races, signal behavior and descriptor ownership |
| [Blood project](https://blood-lang.org/) | The project describes its early development stage | Compiler stability and long-term compatibility |

### External package check

The [atomic implementation](https://github.com/anomalyco/blood/blob/bf8a1b9cafed283b954815a106e3795620f32650/std/sync/atomic.blood#L87-L90) reserves address-based intrinsics for the standard library. In a fresh external library on Blood 0.0.21, `blood check` rejected this function with `unbound_name: std.rt.atomic_load_at`.

```blood
pub fn inspect(addr: u64) -> u64 {
    std.rt.atomic_load_at<u64>(addr, std.sync.Ordering.Acquire)
}
```

This rules out that particular call on the tested compiler. P09 still needs to evaluate public Blood APIs for externally mapped memory. Start with stopped guests and synchronous devices. Investigate upstream changes only if a required operation has no supported implementation.

<!--docz:findings:end-->

<!--docz:conclusion:start-->
## Conclusion

**Answer:** Yes for four boundaries and for the queue. Inconclusive for `machine`.

rust-vmm separates generated declarations (kvm-bindings), typed calls (kvm-ioctls), guest addressing (vm-memory) and host helpers (vmm-sys-util). Those four interfaces justify the `kvm_bindings`, `kvm`, `vm_memory` and `vmm_sys` boundaries. Its queue code is testable without a device, which supports a separate `virtio_queue`. Nothing reviewed here justifies or rules out the `machine` package, which has no upstream counterpart.

Two upstream choices should not be copied. The Rust exit borrows the run mapping and trusts kernel offsets. Our parser also consumes synthetic buffers, so P06 must check every offset and copy output before re-entry. The unsafe Rust slot operation leaves backing lifetime to its caller. P04 must enforce it at the machine boundary.

<!--docz:conclusion:end-->

<!--docz:recommendation:start-->
## Recommendation

Read the [KVM API](https://docs.kernel.org/virt/kvm/api.html) sections on file descriptors, API version, capabilities, vCPU mapping size, user memory regions, TSS address and the shared run structure. Pay particular attention to completion on re-entry and the entry-time behavior of immediate exit. For Linux boot use the [x86 boot protocol](https://docs.kernel.org/arch/x86/boot.html). For device work pin an edition of the [OASIS VirtIO specification](https://docs.oasis-open.org/virtio/virtio/v1.2/virtio-v1.2.html).

Study upstream behavior and author Blood implementations independently. Track provenance and review licenses and notices before incorporating upstream source or generated artifacts.

<!--docz:recommendation:end-->

<!--docz:references:start-->
## References

[INV-0001](../investigation/0001-prepare-blood-vmm-for-phase-0.md) · [DESIGN-0001](../design/0001-kvm-ownership-and-execution.md) · [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md)

<!--docz:references:end-->
