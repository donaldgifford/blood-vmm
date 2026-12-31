---
id: IMPL-0001
title: "Phase 0 feasibility experiments"
status: Draft
author: Donald Gifford
created: 2026-12-24
---

<!-- markdownlint-disable-file MD024 MD025 MD041 -->

# IMPL-0001: Phase 0 feasibility experiments

<!--toc:start-->
<!-- markdownlint-capture -->
<!-- markdownlint-disable MD013 -->
- [Objective](#objective)
- [Scope](#scope)
  - [In Scope](#in-scope)
  - [Out of Scope](#out-of-scope)
- [Implementation Phases](#implementation-phases)
  - [Phase 0a: Build and host contracts](#phase-0a-build-and-host-contracts)
    - [Tasks](#tasks)
    - [Success Criteria](#success-criteria)
  - [Phase 0b: Guest and resource lifecycle](#phase-0b-guest-and-resource-lifecycle)
    - [Tasks](#tasks-1)
    - [Success Criteria](#success-criteria-1)
  - [Phase 0c: Independent device prerequisites](#phase-0c-independent-device-prerequisites)
    - [Tasks](#tasks-2)
    - [Success Criteria](#success-criteria-2)
- [File Changes](#file-changes)
- [Testing Plan](#testing-plan)
- [Dependencies](#dependencies)
- [References](#references)
<!-- markdownlint-restore -->
<!--toc:end-->

<!--docz:objective:start-->
## Objective

**Implements:** [RFC-0001](../rfc/0001-build-reusable-kvm-components-in-blood.md) · [DESIGN-0001](../design/0001-kvm-ownership-and-execution.md) · [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md)

Run twelve experiments, P00–P11, that show what Blood can do at the Linux and KVM boundary. Each result updates a capability in [INV-0005](../investigation/0005-classify-each-package-as-pure-blood-or-wrapped.md), which decides whether a package is pure Blood or needs a wrapper. The first integration target is a one-vCPU guest that writes a byte and halts.

P00 to P08, P04b and P11 have passed. Records are under [docs/evidence](../evidence/README.md), and each lists where the spike differs from its task below. P09 and P10 are open. P12 and P13 are later design spikes for Phase 2 of IMPL-0002 and are recorded there. [INV-0001](../investigation/0001-prepare-blood-vmm-for-phase-0.md) and [INV-0003](../investigation/0003-measure-the-linux-x8664-kvm-abi.md) hold partial local observations.

<!--docz:objective:end-->

<!--docz:scope:start-->
## Scope

<!--docz:in-scope:start-->
### In Scope

- Experiments P00–P11 on a native Linux x86_64 host.
- Development and release builds for every Blood case.
- Independent C reference probes and runners, used only for verification.
- One evidence record per experiment under `docs/evidence/`.
- Capability and package status updates in INV-0005, and an ADR for each wrapper a result calls for.

<!--docz:in-scope:end-->

<!--docz:out-of-scope:start-->
### Out of Scope

- Booting Linux.
- Asynchronous device integration.
- Production isolation.
- Package APIs. Operations move into `vmm_sys`, `kvm_bindings`, `kvm` and `vm_memory` as their gates pass, and Phase 1 validates the packages.

<!--docz:out-of-scope:end-->
<!--docz:scope:end-->

## Implementation Phases

Phase 0 has three parts. Parts 0a and 0b lead to the first guest. Part 0c is independent of it. Check a task only when its evidence record exists.

These rules apply to every experiment:

- Each experiment is a spike: `spikes/pNN/` with a README, exact commands, input fixtures, expected observations and one runner. A spike calls the platform directly and uses no package structure, so a failure points at Blood and not at a package design.
- Operations graduate into `pkg/` once their gate passes. Phase 1 of IMPL-0002 reruns P07 and normal P11 through the public packages.
- Keep every spike after its package passes. Spikes are the smallest reproducers and are rerun on each compiler upgrade.
- Use an isolated process with an external timeout for every real guest.
- A simulated host can exercise errors. It cannot validate ABI lowering or kernel execution.
- Try pure Blood with direct platform FFI first. On a mismatch, save the smallest reproducer and the compiler diagnostics, mark dependent work BLOCKED and continue independent work.
- When Blood cannot express an operation, record the gap in INV-0005 and propose a wrapper in an ADR. A wrapper must pass the same tests.
- Keep C fixtures inside verification targets and C reference runners in separate executables. Build the packages and examples without them in both modes.
- Treat flakiness as a failure pending diagnosis.
- Repetition counts and timeouts are initial lab criteria. Record host load and revise a threshold explicitly if measurements justify it.

---

<!--docz:phase:start-->
### Phase 0a: Build and host contracts

<!--docz:tasks:start-->
#### Tasks

- [x] **P00 • Toolchain and two-runner baseline**
  - Build a minimal executable, a library imported by it and a native test. Pin the exact Blood release or revision, archive hash, C compiler version, target CPU, libc, flags and manifest.
  - Capture `uname -m`, `uname -r`, the C compiler version, `blood --version` and the `/dev/kvm` permissions if present.
  - Run two clean builds, including a clean dependency store. Run tests and the executable on the intended CPU.
  - Check three negative cases: a missing dependency, an import with no declared dependency and an intentionally failing assertion.
  - Establish a separate KVM job that reports BLOCKED on absent or inaccessible hardware.
  - If toolchain availability varies, freeze a known-good build image and rerun.
- [x] **P01 • Direct platform FFI and errno**
  - Build a tiny C fixture with no-argument, machine-word, const-struct and mutable-struct operations. Return zero, a positive value, and minus one with a chosen errno. Add canaries around writable buffers.
  - Compare direct Blood calls to libc `ioctl` with an independent C reference.
  - Exercise a 64-bit value above 32 bits, a read/write buffer, an output-only buffer, a failed ioctl on an invalid descriptor and one on a non-ioctl descriptor. Verify C receives the intended value or pointer.
  - Test that a Blood package without the necessary symbol grant fails to build.
  - On a mismatch, isolate the failing argument shape and stop live calls that use it.
- [x] **P02 • UAPI layout and generation**
  - Build the [C probe](../investigation/0003-measure-the-linux-x8664-kvm-abi.md), a matching Blood reporter and a strict comparator.
  - Cover memory slots, general and special registers, the run header, I/O and MMIO union arms, `immediate_exit`, direction constants and all used requests including architecture setup requests.
  - Populate distinct fields in C and inspect them in Blood, then reverse direction. Verify padding is initialized before calls.
  - Run the generator twice. Perturb one field offset and one request number in test data.
  - Block consumers of a union until Blood can represent or reach its fields. Never use guessed padding to close a mismatch.
- [x] **P03 • Mapping lifetime and address stability**
  - Build an owned mapping with explicit access mode, length and release.
  - Test anonymous private writable RAM and a shared writable file-backed mapping through a temporary file sized before access. Read the latter from a second mapping.
  - Touch first and last bytes, move the owner through containers, apply allocator pressure and verify base and contents.
  - Reject zero length, overflow, an invalid descriptor and a misaligned file offset. Verify failure detection uses the correct sentinel.
  - If a managed buffer moves, use OS mappings exclusively. P07 separately validates the vCPU mapping.
- [x] **P04 • Descriptor and slot ownership**
  - Build an owned descriptor, borrowed access, a slot lease and a fake host that counts close, unregister and unmap calls.
  - Create compile-fail examples for copy, double consumption and use after release. Where static enforcement fails, provide a private owner with checked transitions.
  - Exercise descriptor zero, duplicate slot ID, overlapping regions, map failure, failed registration, failed deregistration, early return and repeated stop.
  - A failed removal must retain RAM until VM destruction is certain.
  - If callers can evade checks through ordinary public APIs, merge the affected owners before proceeding.
- [x] **P04b • Ownership across packages**
  - Added after P04 merged the VM and its RAM. Test whether borrowing can keep them in separate packages: a slot that borrows its RAM, RAM lent by its VM, a layer that owns the machine for one `provide`, and a worker thread that borrows guest memory.
  - Cover a failed removal in each variant that separates the owners.

<!--docz:tasks:end-->

<!--docz:criteria:start-->
#### Success Criteria

- **P00:** identical expected output and test counts on both builds. All three negative cases are visible to CI. A minimal workspace and environment report are saved.
- **P01:** exact values, unchanged guards and correct errno in both modes. Declarations and one native trace are captured.
- **P02:** zero differences, stable regeneration and both corrupt fixtures rejected. Headers, manifests, outputs and diff are saved.
- **P03:** identical address through ownership transfers, coherent shared writes, exactly one unmap and no outstanding test mapping after 1,000 cycles.
- **P04:** each acquired resource released once, no borrowed close and no live slot pointing at released RAM. Compiler diagnostics and the ordered ledger are saved.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->
### Phase 0b: Guest and resource lifecycle

<!--docz:tasks:start-->
#### Tasks

- [x] **P05 • Live KVM control path**
  - Build independent minimal C and Blood probes and compare them on the same host.
  - Open `/dev/kvm` read/write with close-on-exec and require `KVM_GET_API_VERSION == 12`.
  - Query `KVM_CAP_USER_MEMORY`, `KVM_CAP_IMMEDIATE_EXIT` and `KVM_CAP_NR_VCPUS`, obtain the run mapping length and issue `KVM_CREATE_VM` with machine type zero.
  - Check a bad path, simulated access denial, a non-KVM descriptor and a synthetic wrong API version.
  - Compare capability values without converting counts to booleans. Verify close-on-exec and successful cleanup.
  - If C fails too, classify host readiness separately.
- [x] **P06 • Exit parser and response lifetime**
  - Build byte fixtures for port output, repeated port input, MMIO read and write, halt, shutdown, fail-entry and unknown reason.
  - Accept a bounded view and produce owned event data or one pending reply token.
  - Truncate each fixture at field boundaries. Try invalid widths, counts beyond mapping capacity, offsets near the integer maximum and MMIO length nine.
  - Try wrong-sized replies, duplicate replies and a stale token after another run. Simulate an interrupted syscall with old exit bytes.
  - Start with synthetic normalized events before P02, then bind fixtures to verified offsets.
- [x] **P07 • First real guest**
  - Build an independent C reference and a Blood spike that calls libc directly. Use one vCPU, no in-kernel interrupt controller and a zeroed 64 KiB region at guest physical zero. Follow the same host configuration in both runners.
  - Check architecture requirements, including the Intel TSS reservation where applicable. Reserve the required three pages outside RAM with the supported setup ioctl.
  - Run this sequence:
    1. Create the VM, configure required architecture state, register slot zero and create vCPU zero.
    2. Map the shared run area using the kernel-reported length. Read special registers and preserve reset state except for CS base and selector set to zero. Verify real mode. Set RIP to `0x1000` and RFLAGS to `0x2`.
    3. Before entry, place `B0 42 E6 E9 F4` at guest address `0x1000`. This loads AL with `0x42`, outputs it to port `0xe9` and halts.
    4. Require an output exit on port `0xe9`, width one, count one and byte `0x42`. Re-enter to complete the operation and require `KVM_EXIT_HLT`. No serial device is needed.
    5. Tear down using the DESIGN-0001 order. Bound each process to five seconds and fail unexpected exits.
  - Compare normalized C and Blood traces. Change the expected byte to prove the harness detects a mismatch.
  - Diagnose the C reference first if both fail.
- [x] **P08 • Native thread ownership and cancellation**
  - Build a worker that records the Linux thread ID at creation, setup, entry and close. Block it on a host primitive and prove a controller still makes progress.
  - Replace the P07 payload with a tight self-loop (`EB FE`). Keep a separate watchdog process.
  - Request stop before entry, around the entry race, during execution and twice in succession. Use a targeted signal and check the immediate-exit capability.
  - Stop after an I/O exit and verify completion before reporting consistent state. A flag written to a running guest alone is insufficient.
  - If thread identity or a safe stop path cannot be established in Blood, block managed execution and record the gap. Keep synchronous tests under an external watchdog.
- [x] **P11 • Repeated lifecycle and fault injection**
  - Build a table of failure points after open, create VM, allocate, install slot, create vCPU, map, configure, run and dispatch. Inject each independently in the fake host.
  - Repeat real guests in one long-lived process so process exit cannot conceal leaks.
  - Compare warmed-up descriptor and mapping baselines over 1,000 complete cycles. Alternate normal and controlled-stop cases once P08 passes.
  - Track worker count, first failure and cleanup failures separately.
  - Repeat a failed cleanup with retained backing memory inside a disposable subprocess.

<!--docz:tasks:end-->

<!--docz:criteria:start-->
#### Success Criteria

- **P05:** matching API version, capabilities and length, a distinct valid VM handle and correct negative classifications. C and Blood transcripts are recorded, ignoring raw descriptor numbers.
- **P06:** exact expected payloads for valid cases, deterministic errors for malformed cases and no panic or out-of-range access. A minimized failure corpus and test seeds are retained.
- **P07:** 100 consecutive correct transcripts per mode and no outstanding resources. The payload, host capabilities and trace are saved.
- **P08:** 1,000 randomized trials per mode, stable owner ID, no watchdog kills, no lost requests and join within a proposed two seconds per trial. p50, p99 and max latency are reported.
- **P11:** no unexplained live resources or growth trend, all injected failures correctly classified and no hang. A leak blocks promotion of the affected owner.
- Normal-path P11 is evaluated on its own before P08. Mixed P11 is required for managed execution.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->
### Phase 0c: Independent device prerequisites

<!--docz:tasks:start-->
#### Tasks

- [ ] **P09 • Shared memory semantics**
  - Build aligned producer and consumer slots in shared memory. Exchange a sequence, payload and checksum between C and Blood in each direction, with release publication, acquire consumption and a return acknowledgement before reuse.
  - Run one million handoffs per direction with randomized yields, sequence wrap fixtures and bounds checks. Reject deliberate misalignment before atomic access.
  - Inspect optimized loads from externally mutable locations in IR or assembly.
  - Verify the public API permits these accesses under Blood's memory model. Do not infer the contract from x86 behavior alone.
  - If no public API provides the ordering, record the gap. Until an ADR resolves it, restrict access to stopped guests with no concurrent users.
- [ ] **P10 • Event reactor**
  - Build a nonblocking eventfd registered with epoll, a wakeable loop, a shutdown event and a timeout source. Probe timerfd separately if useful. No guest is required.
  - Exercise bursts, coalesced counter reads, empty reads, interrupted waits, removal during dispatch, descriptor reuse and shutdown while idle.
  - Associate registrations with generations to discard stale notifications.
  - If blocked, defer asynchronous backends. Synchronous serial output remains viable.

<!--docz:tasks:end-->

<!--docz:criteria:start-->
#### Success Criteria

- **P09:** zero stale payloads, ordering failures or checksum failures, plus a documented review of aliasing, access width and compiler ordering. Listings and counts are saved. Concurrent queues stay disabled until this gate passes and transport-specific barriers are tested.
- **P10:** 10,000 submitted counter increments accounted for, no stale callback or busy spin and clean shutdown within two seconds. Wakeup counts and resource deltas are saved.
- Neither experiment blocks the first guest.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:file-changes:start-->
## File Changes

| File | Action | Description |
| --- | --- | --- |
| `spikes/pNN/` | Create | One runner and README per experiment |
| `docs/evidence/` | Create | One result record per experiment with inputs and the review decision |
| `tools/abi_check/` | Create | C oracle and comparator for P02 |
| `pkg/vmm_sys/`, `pkg/kvm_bindings/`, `pkg/kvm/`, `pkg/vm_memory/` | Create | Operations that have passed their gate |
| `docs/investigation/0005-classify-each-package-as-pure-blood-or-wrapped.md` | Modify | Capability and package status after each result |
| `docs/adr/` | Create | One ADR per wrapper |

<!--docz:file-changes:end-->

<!--docz:testing:start-->
## Testing Plan

Each experiment is its own test. The gates below combine them into decisions.

| Decision | Required evidence |
| --- | --- |
| Single-vCPU library | P00–P07 and normal-path P11 |
| Managed worker | Single-vCPU gate plus P08 and full P11 |
| Asynchronous reactor | P10 and ownership tests |
| Concurrent VirtIO | Managed worker, P09, P10 and later queue-specific tests |

P07 runs twice, once here as a spike and once in Phase 1 through the packages. The pair of results says where a failure belongs.

| Spike | Packages | Meaning | Action |
| --- | --- | --- | --- |
| Fails | Not run | Blood cannot do this yet | Update the capability in INV-0005, then decide a wrapper in an ADR |
| Passes | Fails | The package design is wrong | Fix DESIGN-0001 or DESIGN-0002. No ADR |
| Passes | Passes | Done | Mark the package Pure in INV-0005 |

Results use four values.

| Status | Meaning |
| --- | --- |
| PASS | Met in pure Blood with direct platform FFI |
| PASS_WITH_WRAPPER | Met through a wrapper that an ADR records |
| FAIL | A mismatch or an unmet threshold |
| BLOCKED | A prerequisite or the hardware is missing |

Record each result with these fields.

```yaml
id: P07
status: BLOCKED
revision: pending
host: pending
compiler_and_flags: pending
header_manifest: pending
commands: []
expected: "OUT e9 42 followed by HLT"
observed: "No Blood or KVM run performed"
artifacts: []
platform_symbols: []
capabilities: []
wrapper_adr: null
reproducer: null
blocked_dependents: []
decision: pending
reviewer: pending
```

Archive the exact failing input before changing an implementation. Re-run dependent experiments after any compiler, ABI, platform FFI, wrapper or ownership change.

<!--docz:testing:end-->

<!--docz:dependencies:start-->
## Dependencies

| ID | Question | Requires | Host | Capabilities |
| --- | --- | --- | --- | --- |
| P00 | Can we reproduce a native build? | None | Ordinary | C01 |
| P01 | Can Blood issue correctly shaped calls? | P00 | Ordinary | C02 |
| P02 | Does Blood match the Linux ABI? | P00, P01 for round trip | Ordinary | C03 |
| P03 | Can we hold stable writable mappings? | P01 | Ordinary | C04 |
| P04 | Can we prevent resource misuse? | P00, P03 for integration | Ordinary | C05 |
| P05 | Can we open KVM and create a VM? | P01, P02 request subset | KVM | C02, C03 |
| P06 | Can we decode exits safely? | P00, P02 for real layouts | Ordinary | C06 |
| P07 | Can a real guest emit a byte and halt? | P02–P06 | KVM | C06 |
| P08 | Can we interrupt a busy guest? | P00 for worker, P07 for guest | Both | C07, C08 |
| P09 | Can we safely share guest data? | P03 | Ordinary | C09 |
| P10 | Can our reactor wake and shut down? | P01, P04 | Ordinary | C10 |
| P11 | Can we repeat, fail and recover? | P07, P08 for busy cases | Both | C05 |

Capability IDs are defined in INV-0005. The schedule and parallel tracks are in [IMPL-0002](../impl/0002-delivery-roadmap.md).

External requirements:

- A pinned Blood toolchain.
- A C compiler and exported Linux UAPI headers for the reference probes. GCC builds them. P00 showed Blood 0.0.21 checks, tests, runs and builds with no `clang` on PATH.
- For hardware jobs, an accessible `/dev/kvm`. A VM runner needs nested virtualization exposed.

<!--docz:dependencies:end-->

<!--docz:references:start-->
## References

[DESIGN-0001](../design/0001-kvm-ownership-and-execution.md) · [DESIGN-0002](../design/0002-repository-layout-and-package-boundaries.md) · [IMPL-0002](../impl/0002-delivery-roadmap.md) · [INV-0003](../investigation/0003-measure-the-linux-x8664-kvm-abi.md) · [INV-0005](../investigation/0005-classify-each-package-as-pure-blood-or-wrapped.md)

<!--docz:references:end-->
