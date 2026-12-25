# Prior work • What to borrow from rust-vmm

[Index](../README.md) · [Runtime design](02-runtime-design.md)

Use the [Linux KVM API](https://docs.kernel.org/virt/kvm/api.html) as the contract. Use [rust-vmm/kvm](https://github.com/rust-vmm/kvm) as the implementation reference. The [former standalone bindings repository](https://github.com/rust-vmm/kvm-bindings) records the transfer in November 2024. Both crates now live together. This makes their joint changes easier to study.

The source links below follow the default branch. Short IDs identify the Git file blobs inspected for this review. Pin full upstream revisions in the implementation manifest before basing tests on them.

## Walk through the Rust implementation

| Read in order | Observation | Blood adaptation |
| --- | --- | --- |
| [Bindings overview](https://github.com/rust-vmm/kvm/blob/HEAD/kvm-bindings/README.md) · 0319e8ac | Generated declarations correspond to a selected header version | Record the UAPI revision separately from host capabilities |
| [x86_64 output](https://github.com/rust-vmm/kvm/blob/HEAD/kvm-bindings/src/x86_64/bindings.rs) · de4a13c6 | Bindgen emits C layouts, including anonymous unions | Generate only the exercised subset and validate against target C |
| [Flexible arrays](https://github.com/rust-vmm/kvm/blob/HEAD/kvm-bindings/src/x86_64/fam_wrappers.rs) · 51e09413 | Variable-length structures get explicit wrappers | Defer CPUID and MSR lists until needed. Check header plus count times stride and cap allocations |
| [Linux ioctl helpers](https://github.com/rust-vmm/vmm-sys-util/blob/HEAD/src/linux/ioctl.rs) · 5c27918c | Low-level helpers distinguish value and pointer forms | Keep the argument shape explicit in each host operation |
| [KVM request definitions](https://github.com/rust-vmm/kvm/blob/HEAD/kvm-ioctls/src/kvm_ioctls.rs) · af802307 | Request definitions live separately from high-level methods | Check every request against compiled C macros |
| [System handle](https://github.com/rust-vmm/kvm/blob/HEAD/kvm-ioctls/src/ioctls/system.rs) · 981f29fc | System-level operations query capabilities and create VMs | Preserve numeric capability results and distinguish returned descriptors |
| [VM handle](https://github.com/rust-vmm/kvm/blob/HEAD/kvm-ioctls/src/ioctls/vm.rs) · 6c612399 | Memory registration is unsafe because the caller controls the backing memory | Keep the mapping alive through a machine-owned slot lease |
| [vCPU handle](https://github.com/rust-vmm/kvm/blob/HEAD/kvm-ioctls/src/ioctls/vcpu.rs) · 651cc368 | The run method returns an exit tied to the mutable vCPU borrow | Initially copy small payloads and keep response destinations private. Test stale replies |
| [Guest memory](https://github.com/rust-vmm/vm-memory/blob/HEAD/src/guest_memory.rs) · 1271d793 | Guest addressing and region access are separate abstractions | Keep address math testable without opening KVM |
| [Volatile memory](https://github.com/rust-vmm/vm-memory/blob/HEAD/src/volatile_memory.rs) · 9229d6c5 | External mutation requires careful access rules | Review Blood aliasing and synchronization independently |
| [VirtIO queue](https://github.com/rust-vmm/vm-virtio/blob/HEAD/virtio-queue/src/queue.rs) · a235136d | Queue state and notifications can be tested separately from devices | Build queue fixtures before integrating disk or networking |

### Three examples to reproduce

1. **Descriptor classes.** Starting from the [Rust crate example](https://docs.rs/kvm-ioctls/latest/kvm_ioctls/), trace which fd receives each operation. Mark every return as a value, a status or a new owner. Convert this table into fake-host expectations for P05 and P07.
2. **Exit lifetime.** Follow the Rust I/O branch from the exit discriminator to the data offset. In Blood, force a second exit before attempting to answer the first token. The stale reply must fail without touching the current run area.
3. **Registration safety.** Trace the safety comment around registering a memory region. Try to drop the backing mapping while the VM slot survives. Require compile rejection or a tested owner check.

For optional differential testing, run an independent Rust example with the same five guest bytes, RAM layout and CPU state as P07. Compare API version, exit order, port, width, count, payload and termination. Exclude host addresses, descriptors and timings. Investigate differences against the kernel contract. Keep Rust optional for normal Blood builds.

## Blood evidence and unresolved questions

| Evidence | What it establishes | What still needs testing |
| --- | --- | --- |
| [FFI guide](https://github.com/anomalyco/blood/blob/HEAD/docs/guide/ffi.md) · 975699ac | External services, symbol grants, C source builds, pointer conventions and C layout declarations | Nested UAPI layout, variadic lowering, signal-safe entry and release builds |
| [OS declarations](https://github.com/anomalyco/blood/blob/HEAD/std/os.blood) · 4c5d774e | Existing ioctl uses a mutable SockValue | General scalar and arbitrary structure forms need validation |
| [Performance implementation](https://github.com/anomalyco/blood/blob/HEAD/std/perf.blood) · f11f5597 | Private shared writable mapping and runtime atomic operations have a working design precedent | Availability and guarantees for external packages remain open |
| [Poll declarations](https://github.com/anomalyco/blood/blob/HEAD/std/os/poll.blood) · c9962215 | Linux epoll and eventfd declarations exist | Shutdown races, signal behavior and descriptor ownership |
| [Blood project](https://blood-lang.org/) | The project describes its early development stage | Compiler stability and long-term compatibility |

## Normative reading for implementers

Read the [KVM API](https://docs.kernel.org/virt/kvm/api.html) sections on file descriptors, API version, capabilities, vCPU mapping size, user memory regions, TSS address and the shared run structure. Pay particular attention to completion on re-entry and the entry-time behavior of immediate exit. For Linux boot use the [x86 boot protocol](https://docs.kernel.org/arch/x86/boot.html). For device work pin an edition of the [OASIS VirtIO specification](https://docs.oasis-open.org/virtio/virtio/v1.2/virtio-v1.2.html).

Study upstream behavior and author Blood implementations independently. Track provenance and review licenses and notices before incorporating upstream source or generated artifacts.
