# PKG-02 • `kvm` and `vm_memory`

Recorded 2026-12-30. Fields are defined in [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md). This is a package record: it covers the second task of Phase 1 in [IMPL-0002](../impl/0002-delivery-roadmap.md).

```yaml
id: PKG-02
status: PASS
revision: 889d4e5
host: Linux 6.18.68 x86_64, Intel VT-x with unrestricted guest, 16 CPUs, /dev/kvm read-write
compiler_and_flags: blood 0.0.26 (9278c48e, store vintage 33f2e756), development and release profiles
header_manifest: null
commands: ["tests/run.sh"]
expected: "Both packages pass their tests alone in both profiles, on a fake host and on real KVM, depend only on what DESIGN-0002 allows, reject misuse at compile time, and fail their tests when a defect is planted"
observed: "66 of 66 tests passed in both profiles, 10 of them on real KVM. The dependency check passed and its control failed as it should. 28 misuse cases were rejected with the expected diagnostic and no other, and 3 correct-use controls were accepted. 28 of 28 planted defects failed at least one test"
artifacts: ["pkg/kvm/", "pkg/vm_memory/", "pkg/kvm_bindings/", "tests/refused/", "tests/run.sh", "tools/depcheck/"]
platform_symbols: ["ioctl", "pthread_sigmask", "sigtimedwait", "tgkill", "getpid", "gettid"]
capabilities: [C02, C03, C04, C05, C06, C07, C08]
wrapper_adr: null
reproducer: null
blocked_dependents: []
decision: "Both packages are pure Blood. machine can be built on them, with the vCPU held by the function that runs it"
reviewer: pending
```

> **Corrected by [PKG-03](pkg-03.md).** At this revision a vCPU did not borrow its VM, so a VM could be closed while a vCPU was open and the kernel still held its slots. PKG-03 fixed that. The finding below that the function running a vCPU holds it is superseded: the machine runs it inside one operation.

## What was built

- **`kvm`** has five owners, each linear: `Kvm`, `Vm`, `Pin`, `Vcpu` and `Reply`. Descriptors are `vmm_sys.Fd` values. KVM and signal calls go through one keyed service with a live layer and a fake layer. Its only FFI symbols are `ioctl` and five signal and thread calls.
- **Exits are typed and own their payload.** `Vcpu.run` returns a step. An input exit carries a `Reply` that borrows the vCPU and must be given exactly once. Malformed exit records are refused with a reason.
- **The stop signal** is a value made by `StopSignal.block`, with the number chosen by the caller, as [ADR-0002](../adr/0002-stop-a-running-vcpu-with-a-blocked-signal-and-the-kvm-signal.md) decides. `Vcpu.accept` keeps the thread's signal mask inside `KVM_RUN` and removes only that signal from it.
- **`vm_memory`** has `Region`, a mapping with a guest address, and `Memory`, a set of regions that do not overlap. It depends on `vmm_sys` only.
- **`kvm_bindings`** gained 16 run page offsets. The C oracle checks each with `offsetof`.

## Tests

| Group | Tests | What they show |
| --- | --- | --- |
| `kvm` on the fake host | 8 | Release order. A failure at each of 9 acquisition points leaves nothing. A failed slot removal closes the VM before the RAM is unmapped. A pin is refused by the wrong VM and by the wrong proof. An old API version closes the device |
| `kvm` exit records | 11 | Port and MMIO exits in both directions, replies landing where the header puts them, a wrong-sized reply returned, and every refusal: truncated page, direction, width, count, range and MMIO length |
| `kvm` on real KVM | 10 | Guests that write a port, read a port, write and read outside RAM, and halt. The reply reaches the guest. Registers read back. `immediate_exit` works. 50 lifecycles leave descriptors where they were. A spinning guest is stopped from another thread 20 times with one signal taken each time |
| `vm_memory` | 10 | Empty, unaligned, wrapping and overlapping regions refused before the host is asked. Bytes at each end of each region. Every range outside a region refused. Partial failure and failed unmap. Two tests on Linux |
| `vmm_sys`, `kvm_abi` | 27 | As in [PKG-01](pkg-01.md), plus the offsets |

## Misuse the compiler rejects

28 cases across three packages. Each must draw the named diagnostic and no other kind. The cases added here:

| Case | Diagnostic |
| --- | --- |
| Running or closing a vCPU while a reply is owed | `live_view` |
| Dropping a reply | `linear_not_consumed` |
| Freeing RAM while a pin borrows it, directly or through `Memory` | `live_view` |
| Adding a region, or freeing the memory, while a region is lent | `live_view` |
| Dropping a vCPU or a `Memory` | `linear_not_consumed` |
| Forging the proof that a VM closed, a stop signal or a region | `privacy_violation` |
| Matching on a step, calling the host service, or taking a mapping out of a region | `privacy_violation` |
| Reading the run page from outside `kvm` | `sealed_field_read` |

The pin and region cases close the chain ADR-0001 asked for: a region lends its mapping, a pin borrows it, and the memory cannot be freed until the pin ends.

## Planted defects

28 defects, each caught. The 19 added here cover the API version check, slot removal, both pin checks, the interrupted run, every exit record bound, the reply size, the signal number, the in-run signal mask, `immediate_exit`, and five in `vm_memory`.

## Findings

- **A machine layer cannot hold the vCPU it runs.** `Vcpu.run` takes a `mut` borrow, which is what keeps a second run out while a reply is owed. A layer's operations cannot take a `mut` borrow of layer state. The tests keep the device, the RAM, the VM and its pins in a layer and the vCPU as a local of the function that runs it. `machine` should do the same. P11 held the vCPU in the layer, with a `run` that had no reply.
- **A reply has no way out but an answer.** Tearing down with a reply owed means answering it, with zeros if nothing better.
- **A value cannot be moved into the same call as a value that borrows it.** A helper that takes both the pin and its RAM does not compile.
- **`blood map --deps` names directories under a nested member.** `tools/depcheck` now cuts each side back to its workspace member. The check in PKG-01 passed with no dependencies to see.
- **The planted in-run mask defect did not hang.** The test failed inside the run limit, so the gate's timeout was not needed. Why it returned is not explained.

## Not covered

- **Injected failures on real KVM.** They run against the fake host.
- **More than one vCPU, more than one slot in use, and string I/O with a count above one on real KVM.**
- **`KVM_EXIT_INTERNAL_ERROR`, `FAIL_ENTRY` and `SHUTDOWN` on real KVM.** They are parsed from hand-built records.
- **The glibc `sigset_t` and `timespec` layouts in `kvm`.** P08 checked them with static assertions. The package gate does not.
- **Concurrent access to guest memory.** `vm_memory` is synchronous. C09 is still open.
- **A range that crosses two adjacent regions.** It was refused when this was recorded. [PKG-06](pkg-06.md) allows it.
- **`Fd.adopt` is trusted**, as PKG-01 notes. `kvm` uses it for the VM and vCPU descriptors.
- **One Intel host and one compiler.**
