# PKG-03 • `vm_device`, `machine` and the guest example

Recorded 2026-12-30. Fields are defined in [IMPL-0001](../impl/0001-phase-0-feasibility-experiments.md). This is a package record: it covers the last three tasks of Phase 1 in [IMPL-0002](../impl/0002-delivery-roadmap.md). It also records a defect in `kvm` as [PKG-02](pkg-02.md) left it, and the fix.

```yaml
id: PKG-03
status: PASS
revision: 1a9c2ad
host: Linux 6.18.68 x86_64, Intel VT-x with unrestricted guest, 16 CPUs, /dev/kvm read-write
compiler_and_flags: blood 0.0.26 (9278c48e, store vintage 33f2e756), development and release profiles
header_manifest: null
commands: ["tests/run.sh"]
expected: "Both packages pass their tests alone in both profiles. A guest example that uses only public packages prints what the P07 C reference prints and runs 1,000 machines in one process with nothing left behind, as P11 did"
observed: "95 of 95 tests passed in both profiles, 19 of them on real KVM. 39 misuse cases were rejected with the expected diagnostic and no other, and 5 correct-use controls were accepted. 44 of 44 planted defects failed at least one test. The example's trace matched the C reference in 20 of 20 runs per profile. Its 1,000 machines had no failed cycle, no descriptor or mapping growth and no signal left pending, in both profiles"
artifacts: ["pkg/vm_device/", "pkg/machine/", "examples/hello_guest/", "pkg/kvm/", "tests/refused/", "tests/conformance/kvm_lifetime/", "tests/run.sh"]
platform_symbols: []
capabilities: [C05, C07, C08]
wrapper_adr: null
reproducer: "tests/conformance/kvm_lifetime/vm_outlives_fd.c"
blocked_dependents: []
decision: "Phase 1 is complete in pure Blood. A vCPU borrows its VM and is run inside one machine operation"
reviewer: pending
```

## A defect in `kvm`, and its fix

- **What was wrong.** As PKG-02 left it, a vCPU did not borrow its VM, so `Vm.close` could run while a vCPU was open. The kernel keeps a VM and its slots for as long as one of its vCPU descriptors is open. The value `Vm.close` returns is the proof that lets a slot be discarded after its removal failed, and the RAM under it freed. With a vCPU still open that proof was false.
- **What it allowed.** `tests/conformance/kvm_lifetime/vm_outlives_fd.c` closes the VM descriptor, unmaps guest RAM with the slot installed, maps other memory at that address and runs the vCPU. The guest read the other memory. On this host it printed `run=0 exit=2 guest_read=0x99`.
- **How it was found.** A misuse case for `machine` took a vCPU out of the machine's `provide`, and the compiler accepted it.
- **The fix.** `Vm.create_vcpu` returns a vCPU that borrows the VM. Closing the VM first is now `live_view`, checked by `tests/refused/kvm/close_vm_while_vcpu_lives.blood`. The gate also runs the C program, so a kernel that stops behaving this way is noticed.
- **What it did not affect.** No test or spike closed a VM before its vCPU. The fault was in what the API allowed.

## What was built

- **`vm_device`** is a `Bus` of address ranges that do not overlap, and a `Devices` service with `read` and `write`. A bus finds the device that claims all of an access and calls it with the offset inside its range. It accepts widths of 1, 2, 4 and 8 bytes. It has no dependencies.
- **`machine`** is the layer [ADR-0001](../adr/0001-tie-guest-ram-to-kvm-slots-with-borrowed-pins-inside-a-machine.md) describes. `Machine.Up` takes the RAM ranges and holds the KVM device, the RAM, and the VM with one slot per range. Its service has `load`, `read`, `ram_len`, `run_len` and `run`.
- **`Machine.run`** creates a vCPU, applies a start, runs it, routes port exits to one bus and memory exits to another, and closes the vCPU, all in one call. An unclaimed write is dropped. An unclaimed read gives `0xFF` in every byte.
- **`StopHandle`**, which [PKG-04](pkg-04.md) later replaced with `Control`, stops a run from another thread as [ADR-0002](../adr/0002-stop-a-running-vcpu-with-a-blocked-signal-and-the-kvm-signal.md) decides. It holds a flag, the worker's thread ID and the signal. A stop asked before the run starts is honoured without entering the guest.
- **`Teardown`** counts the teardown steps the host refused, because a layer cannot return them.
- **`machine.x86_64`** is the architecture module. It has one start, 16-bit real mode at an entry below 64 KiB, and the TSS address.
- **`examples/hello_guest`** has two modes. `trace` runs one guest and prints the P07 transcript. `cycles` runs 1,000 machines: even ones halt, odd ones spin and are stopped from another thread once their first write has been seen.

## Tests

| Group | Tests | What they show |
| --- | --- | --- |
| `vm_device` | 7 | Empty, wrapping and overlapping ranges refused, adjacent ones accepted, the last address of all usable. An access is claimed only when all of it lies in one range. A refused access reaches no device and leaves a read buffer alone |
| `machine` on the fake host | 13 | Acquisition and release order. A slot per region, numbered in order. A failure at each of 9 acquisition points, and at the second mapping, slot and run, leaves nothing. Failed slot removal, unmap and close are each counted. A vCPU is closed when its start or run fails, before the VM. A stop asked first never enters the guest |
| `machine` on real KVM | 9 | Port and memory exits reach their devices with the right offset and value. Unclaimed reads give `0xFF`. The guest and the machine see the same RAM, in one region and in two. A vCPU number runs once per machine. 50 machines leave descriptors where they were. A spinning guest is stopped through the handle 20 times |
| `kvm`, `vm_memory`, `vmm_sys`, `kvm_abi` | 66 | As in [PKG-02](pkg-02.md), with the `kvm` rig reworked so a vCPU stays inside a layer operation |

## Misuse the compiler rejects

39 cases across five packages. The cases added here:

| Case | Diagnostic |
| --- | --- |
| Closing a VM while one of its vCPUs exists | `live_view` |
| Forging a bus, a stop handle or a teardown counter | `privacy_violation` |
| Reading a bus's ranges, or clearing a stop flag | `sealed_field_read` |
| Calling the width check, the dispatcher, the run loop or the worker registration | `unbound_name` |
| Giving a machine a teardown counter that is a local | `layer_captures_borrow` |

A private function of another package is reported as `unbound_name`, not as a privacy violation.

## Planted defects

44 defects, each caught. The 16 added here cover the bus overlap check, range bound, width, offset and device number, slot numbering, each counted teardown failure, the vCPU close report, the real mode entry bound, the stop flag, the signal acceptance, the stop request, the open bus value and MMIO routing. Two would leave a guest that nothing can stop, so they run without the KVM tests and the fake-host tests catch them.

## Findings

- **A layer operation cannot return a value that borrows layer state** (`view_escapes`). With the vCPU borrowing the VM, the machine cannot hand one out. PKG-02 said the function that runs a vCPU would hold it. That is superseded: the vCPU is a local of the function `Machine.run` calls.
- **Each vCPU number runs once per machine.** KVM keeps a vCPU until its VM is gone, so a second `Machine.run` with the same number fails with `EEXIST`. A guest that was stopped cannot be resumed. Phase 2 needs a vCPU that lasts across calls. One candidate is a vCPU held in a mutex in the layer, which has not been tried.
- **The example cannot read the vCPU's registers.** Its `api` and `real_mode` lines are what the machine guarantees, not values read back. P07's guest read them.
- **A layer takes a value with interior mutability only as a function parameter**, not as a local. The `provide` of a machine therefore sits in a function that takes the teardown counter.
- **`machine` depends on `kvm_bindings`** for the register layouts. DESIGN-0002's table did not list that pair. It does now.
- **No stop signal arrived late** in the 1,000 cycles of either profile. The worker took every one before its run returned.

## Not covered

- **More than one vCPU, and one machine used from two threads.**
- **Resuming a guest after a halt or a stop.**
- **String I/O with a count above one, and port access wider than one byte through a bus, on real KVM.** The dispatcher splits them. Only the fake path and one-byte accesses are tested.
- **Starts other than real mode.** Linux boot needs protected or long mode.
- **Injected failures on real KVM.** They run against the fake host.
- **A failed close of the KVM device** is counted by the same code as the VM close, and has no test of its own.
- **Stops that land during machine setup** are not counted separately from stops that land in the guest. The example waits for the guest's first write. The package test varies a delay.
- **One Intel host, one kernel and one compiler.** The kernel check ran on Linux 6.18.68 only.
